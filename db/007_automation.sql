-- Additive migration, after 006. Run as original migration owner, on development.
BEGIN;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE ROLE looma_worker NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS;
GRANT USAGE ON SCHEMA looma TO looma_worker;
CREATE TABLE looma.booking_settings (
 business_id uuid PRIMARY KEY REFERENCES looma.businesses(id), weekdays integer[] NOT NULL DEFAULT ARRAY[1,2,3,4,5], opens time NOT NULL DEFAULT '08:00', closes time NOT NULL DEFAULT '17:00', enforce_hours boolean NOT NULL DEFAULT true,
 owner_email text NOT NULL DEFAULT '', enabled boolean NOT NULL DEFAULT false, untouched boolean NOT NULL DEFAULT true, due_followup boolean NOT NULL DEFAULT true, reminder boolean NOT NULL DEFAULT true, after_visit boolean NOT NULL DEFAULT false, quote_followup boolean NOT NULL DEFAULT false,
 templates jsonb NOT NULL DEFAULT '{}'::jsonb, CHECK(opens<closes), CHECK(weekdays <@ ARRAY[1,2,3,4,5,6,7] AND cardinality(weekdays)>0), CHECK(length(owner_email)<=254), CHECK(jsonb_typeof(templates)='object' AND octet_length(templates::text)<=30000));
CREATE TABLE looma.appointments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), business_id uuid NOT NULL REFERENCES looma.businesses(id), lead_id uuid NOT NULL REFERENCES looma.leads(id), assigned_to text NOT NULL, title text NOT NULL CHECK(length(title) BETWEEN 1 AND 120), location text NOT NULL DEFAULT '' CHECK(length(location)<=500), starts_at timestamptz NOT NULL, ends_at timestamptz NOT NULL, status text NOT NULL DEFAULT 'scheduled' CHECK(status IN ('scheduled','cancelled','completed')), revision integer NOT NULL DEFAULT 1, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), CHECK(ends_at>starts_at AND ends_at<=starts_at+interval '12 hours'),
 EXCLUDE USING gist (business_id WITH =,assigned_to WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&) WHERE (status='scheduled'));
CREATE UNIQUE INDEX one_active_appointment ON looma.appointments(lead_id) WHERE status='scheduled';
CREATE INDEX appointment_calendar ON looma.appointments(business_id,starts_at);
CREATE TABLE looma.automation_jobs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), business_id uuid NOT NULL REFERENCES looma.businesses(id), lead_id uuid NOT NULL REFERENCES looma.leads(id), appointment_id uuid REFERENCES looma.appointments(id), appointment_revision integer, kind text NOT NULL CHECK(kind IN ('untouched','due_followup','reminder','after_visit','quote_followup')), event_key text NOT NULL UNIQUE, due_at timestamptz NOT NULL, next_attempt timestamptz NOT NULL, state text NOT NULL DEFAULT 'scheduled' CHECK(state IN ('scheduled','leased','sent','failed','cancelled')), attempts integer NOT NULL DEFAULT 0, lease_token uuid, prepared_token uuid, lease_until timestamptz, first_attempt timestamptz, payload jsonb, provider_id text, reason text, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX automation_due ON looma.automation_jobs(next_attempt) WHERE state IN ('scheduled','leased');
CREATE INDEX automation_history ON looma.automation_jobs(business_id,created_at DESC);
-- Migration owner is trusted; public/runtime roles cannot invoke worker functions or write queue records.
CREATE POLICY automation_definer_lead_read ON looma.leads FOR SELECT TO CURRENT_USER USING(true);
CREATE POLICY automation_definer_lead_update ON looma.leads FOR UPDATE TO CURRENT_USER USING(true) WITH CHECK(true);
DO $$ DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['booking_settings','appointments','automation_jobs'] LOOP
 EXECUTE format('ALTER TABLE looma.%I ENABLE ROW LEVEL SECURITY',t); EXECUTE format('ALTER TABLE looma.%I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY definer_all ON looma.%I FOR ALL TO %I USING(true) WITH CHECK(true)',t,current_user);
 EXECUTE format('CREATE POLICY tenant_read ON looma.%I FOR SELECT TO looma_runtime USING(EXISTS(SELECT 1 FROM looma.businesses b WHERE b.id=%I.business_id))',t,t);
END LOOP; END $$;
GRANT SELECT ON looma.appointments TO looma_runtime;
GRANT SELECT ON looma.booking_settings TO looma_runtime;
GRANT SELECT(id,business_id,lead_id,appointment_id,kind,due_at,state,attempts,reason,created_at,updated_at) ON looma.automation_jobs TO looma_runtime;
CREATE FUNCTION looma.booking_member(bid uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ SELECT looma.actor() IS NOT NULL AND (looma.is_owner(bid) OR EXISTS(SELECT 1 FROM looma.members WHERE business_id=bid AND user_id=looma.actor())) $$;
CREATE FUNCTION looma.booking_team(bid uuid) RETURNS TABLE(user_id text,label text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ BEGIN
 IF NOT looma.booking_member(bid) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT b.owner_id,'Business owner'::text FROM looma.businesses b WHERE b.id=bid UNION ALL SELECT m.user_id,coalesce((SELECT i.email FROM looma.invitations i WHERE i.business_id=bid AND i.accepted_by=m.user_id ORDER BY i.accepted_at DESC LIMIT 1),'Team member') FROM looma.members m WHERE m.business_id=bid;
END $$;
CREATE FUNCTION looma.save_booking_settings(bid uuid,cfg jsonb) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ DECLARE mail text:=looma.actor_email(); BEGIN
 IF NOT looma.is_owner(bid) OR mail IS NULL OR mail !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN RAISE EXCEPTION 'Owner required' USING ERRCODE='42501'; END IF;
 INSERT INTO looma.booking_settings(business_id,weekdays,opens,closes,enforce_hours,owner_email,enabled,untouched,due_followup,reminder,after_visit,quote_followup,templates)
 VALUES(bid,ARRAY(SELECT jsonb_array_elements_text(cfg->'weekdays')::int), (cfg->>'opens')::time,(cfg->>'closes')::time,(cfg->>'enforceHours')::boolean,mail,(cfg->>'enabled')::boolean,(cfg->>'untouched')::boolean,(cfg->>'dueFollowup')::boolean,(cfg->>'reminder')::boolean,(cfg->>'afterVisit')::boolean,(cfg->>'quoteFollowup')::boolean,cfg->'templates')
 ON CONFLICT(business_id) DO UPDATE SET weekdays=excluded.weekdays,opens=excluded.opens,closes=excluded.closes,enforce_hours=excluded.enforce_hours,owner_email=excluded.owner_email,enabled=excluded.enabled,untouched=excluded.untouched,due_followup=excluded.due_followup,reminder=excluded.reminder,after_visit=excluded.after_visit,quote_followup=excluded.quote_followup,templates=excluded.templates;
 -- Disabling rules cancels existing jobs, never replays them on enabling.
 UPDATE looma.automation_jobs j SET state='cancelled',reason='Automation disabled',payload=NULL,updated_at=now() WHERE j.business_id=bid AND j.state IN ('scheduled','leased') AND NOT ((cfg->>'enabled')::boolean AND CASE j.kind WHEN 'untouched' THEN (cfg->>'untouched')::boolean WHEN 'due_followup' THEN (cfg->>'dueFollowup')::boolean WHEN 'reminder' THEN (cfg->>'reminder')::boolean WHEN 'after_visit' THEN (cfg->>'afterVisit')::boolean ELSE (cfg->>'quoteFollowup')::boolean END);
END $$;
CREATE FUNCTION looma.save_appointment(bid uuid,lid uuid,aid uuid,rev integer,assignee text,caption text,place text,start_time timestamptz,end_time timestamptz,operation text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE l looma.leads%ROWTYPE; a looma.appointments%ROWTYPE; s looma.booking_settings%ROWTYPE; zone text; local_start timestamp; local_end timestamp; result uuid;
BEGIN
 IF NOT looma.booking_member(bid) THEN RAISE EXCEPTION 'Access denied' USING ERRCODE='42501'; END IF;
 SELECT * INTO l FROM looma.leads WHERE id=lid AND business_id=bid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Lead unavailable'; END IF;
 IF aid IS NOT NULL THEN SELECT * INTO a FROM looma.appointments WHERE id=aid AND business_id=bid AND lead_id=lid FOR UPDATE; IF NOT FOUND OR a.revision<>rev OR a.status<>'scheduled' THEN RAISE EXCEPTION 'Appointment changed; refresh'; END IF; END IF;
 IF operation IN ('book','reschedule') THEN
  IF (operation='book')<>(aid IS NULL) OR l.archived_at IS NOT NULL OR l.stage IN ('Won','Lost') THEN RAISE EXCEPTION 'Lead unavailable for booking'; END IF;
  IF start_time IS NULL OR end_time IS NULL OR start_time<now() OR end_time<=start_time OR end_time>start_time+interval '12 hours' THEN RAISE EXCEPTION 'Choose valid future appointment times'; END IF;
  SELECT timezone INTO zone FROM looma.businesses WHERE id=bid;
  IF NOT EXISTS(SELECT 1 FROM looma.booking_team(bid) t WHERE t.user_id=assignee) THEN RAISE EXCEPTION 'Choose a current team member'; END IF;
  SELECT * INTO s FROM looma.booking_settings WHERE business_id=bid;
  local_start:=start_time AT TIME ZONE zone; local_end:=end_time AT TIME ZONE zone;
  IF coalesce(s.enforce_hours,true) AND (local_start::date<>local_end::date OR NOT (extract(isodow FROM local_start)::int=ANY(coalesce(s.weekdays,ARRAY[1,2,3,4,5]))) OR local_start::time<coalesce(s.opens,'08:00'::time) OR local_end::time>coalesce(s.closes,'17:00'::time)) THEN RAISE EXCEPTION 'Outside business hours'; END IF;
  IF aid IS NULL THEN INSERT INTO looma.appointments(business_id,lead_id,assigned_to,title,location,starts_at,ends_at) VALUES(bid,lid,assignee,caption,place,start_time,end_time) RETURNING id INTO result;
  ELSE UPDATE looma.appointments SET assigned_to=assignee,title=caption,location=place,starts_at=start_time,ends_at=end_time,revision=revision+1,updated_at=now() WHERE id=aid RETURNING id INTO result; END IF;
  UPDATE looma.leads SET stage='Appointment Booked' WHERE id=lid AND stage IN ('New Lead','Contacted','Qualified','Appointment Completed');
 ELSIF operation IN ('cancel','complete') AND aid IS NOT NULL THEN
  IF operation='complete' AND a.starts_at>now() THEN RAISE EXCEPTION 'Appointment has not started'; END IF;
  UPDATE looma.appointments SET status=CASE WHEN operation='cancel' THEN 'cancelled' ELSE 'completed' END,revision=revision+1,updated_at=now() WHERE id=aid RETURNING id INTO result;
  IF l.archived_at IS NULL THEN UPDATE looma.leads SET stage=CASE WHEN operation='cancel' THEN 'Qualified' ELSE 'Appointment Completed' END WHERE id=lid AND stage='Appointment Booked'; END IF;
 ELSE RAISE EXCEPTION 'Invalid operation'; END IF;
 INSERT INTO looma.activity(business_id,lead_id,actor_id,event,changes) VALUES(bid,lid,looma.actor(),'Appointment '||operation,jsonb_build_object('appointment_id',result));
 RETURN result;
END $$;
CREATE FUNCTION looma.enqueue_automation(bid uuid,lid uuid,aid uuid,arev int,k text,ek text,due timestamptz) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
 INSERT INTO looma.automation_jobs(business_id,lead_id,appointment_id,appointment_revision,kind,event_key,due_at,next_attempt)
 SELECT bid,lid,aid,arev,k,ek,due,due FROM looma.booking_settings s WHERE s.business_id=bid AND s.enabled AND CASE k WHEN 'untouched' THEN s.untouched WHEN 'due_followup' THEN s.due_followup WHEN 'reminder' THEN s.reminder WHEN 'after_visit' THEN s.after_visit WHEN 'quote_followup' THEN s.quote_followup ELSE false END ON CONFLICT(event_key) DO NOTHING
$$;
CREATE FUNCTION looma.queue_lead_events() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ DECLARE zone text; BEGIN
 IF TG_OP='UPDATE' THEN
  UPDATE looma.automation_jobs SET state='cancelled',reason='Lead changed',payload=NULL,updated_at=now() WHERE lead_id=NEW.id AND state IN ('scheduled','leased') AND (NEW.archived_at IS NOT NULL OR NEW.stage IN ('Won','Lost') OR (kind IN ('reminder','after_visit','quote_followup') AND (NEW.contact_consent IS DISTINCT FROM true OR NEW.email='')) OR (kind='untouched' AND NEW.stage<>'New Lead') OR (kind='quote_followup' AND NEW.stage<>'Quote Sent') OR (kind='due_followup' AND NEW.follow_up IS DISTINCT FROM OLD.follow_up));
 END IF;
 IF NEW.archived_at IS NOT NULL OR NEW.stage IN ('Won','Lost') THEN RETURN NEW; END IF;
 IF TG_OP='INSERT' AND NEW.stage='New Lead' THEN PERFORM looma.enqueue_automation(NEW.business_id,NEW.id,NULL,NULL,'untouched',NEW.id||':untouched',now()+interval '24 hours'); END IF;
 IF NEW.stage='Quote Sent' AND NEW.contact_consent IS TRUE AND NEW.email<>'' THEN IF TG_OP='INSERT' OR OLD.stage IS DISTINCT FROM NEW.stage THEN PERFORM looma.enqueue_automation(NEW.business_id,NEW.id,NULL,NULL,'quote_followup',NEW.id||':quote:'||NEW.revision,now()+interval '3 days'); END IF; END IF;
 IF NEW.follow_up IS NOT NULL THEN IF TG_OP='INSERT' OR OLD.follow_up IS DISTINCT FROM NEW.follow_up THEN SELECT timezone INTO zone FROM looma.businesses WHERE id=NEW.business_id; PERFORM looma.enqueue_automation(NEW.business_id,NEW.id,NULL,NULL,'due_followup',NEW.id||':due:'||NEW.revision,(NEW.follow_up+time '09:00') AT TIME ZONE zone); END IF; END IF;
 RETURN NEW; END $$;
CREATE TRIGGER automation_lead_events AFTER INSERT OR UPDATE ON looma.leads FOR EACH ROW EXECUTE FUNCTION looma.queue_lead_events();
CREATE FUNCTION looma.queue_appointment_events() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ BEGIN
 UPDATE looma.automation_jobs SET state='cancelled',reason='Appointment changed',payload=NULL,updated_at=now() WHERE appointment_id=NEW.id AND state IN ('scheduled','leased');
 IF NEW.status='scheduled' THEN PERFORM looma.enqueue_automation(NEW.business_id,NEW.lead_id,NEW.id,NEW.revision,'reminder',NEW.id||':reminder:'||NEW.revision,greatest(now(),NEW.starts_at-interval '24 hours'));
 ELSIF NEW.status='completed' THEN PERFORM looma.enqueue_automation(NEW.business_id,NEW.lead_id,NEW.id,NEW.revision,'after_visit',NEW.id||':after:'||NEW.revision,now()+interval '24 hours'); END IF;
 RETURN NEW; END $$;
CREATE TRIGGER automation_appointment_events AFTER INSERT OR UPDATE ON looma.appointments FOR EACH ROW EXECUTE FUNCTION looma.queue_appointment_events();
-- Worker returns only leased jobs. Bounded retries inside provider idempotency window.
CREATE FUNCTION looma.claim_automation() RETURNS TABLE(id uuid,token uuid) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ BEGIN
 UPDATE looma.automation_jobs j SET state='failed',reason='Retry window expired; review delivery',payload=NULL,updated_at=now() WHERE j.state IN ('scheduled','leased') AND (j.state='scheduled' OR j.lease_until<now()) AND (j.attempts>=3 OR j.first_attempt<now()-interval '20 hours');
 RETURN QUERY WITH picked AS (SELECT j.id FROM looma.automation_jobs j WHERE j.next_attempt<=now() AND (j.state='scheduled' OR (j.state='leased' AND j.lease_until<now())) AND j.attempts<3 ORDER BY j.next_attempt,j.id LIMIT 1 FOR UPDATE SKIP LOCKED) UPDATE looma.automation_jobs j SET state='leased',lease_token=gen_random_uuid(),lease_until=now()+interval '5 minutes',updated_at=now() FROM picked WHERE j.id=picked.id RETURNING j.id,j.lease_token;
END $$;
CREATE FUNCTION looma.prepare_automation(jid uuid,tok uuid,sender text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE j looma.automation_jobs%ROWTYPE; l looma.leads%ROWTYPE; a looma.appointments%ROWTYPE; s looma.booking_settings%ROWTYPE; b looma.businesses%ROWTYPE; dest text; subj text; body text; timing text:=''; p jsonb; eligible boolean; receipt_hash text;
BEGIN
 SELECT * INTO j FROM looma.automation_jobs WHERE id=jid AND lease_token=tok AND state='leased' AND lease_until>now() FOR UPDATE; IF NOT FOUND OR j.prepared_token=tok THEN RETURN NULL; END IF;
 SELECT * INTO l FROM looma.leads WHERE id=j.lead_id AND business_id=j.business_id;
 SELECT * INTO s FROM looma.booking_settings WHERE business_id=j.business_id; SELECT * INTO b FROM looma.businesses WHERE id=j.business_id;
 IF j.appointment_id IS NOT NULL THEN SELECT * INTO a FROM looma.appointments WHERE id=j.appointment_id AND business_id=j.business_id; timing:=to_char(a.starts_at AT TIME ZONE b.timezone,'Mon DD, YYYY HH12:MI AM')||' ('||b.timezone||')'; END IF;
 eligible:=coalesce(s.enabled,false) AND l.id IS NOT NULL AND l.archived_at IS NULL AND l.stage NOT IN ('Won','Lost') AND (CASE WHEN j.kind IN ('untouched','due_followup') THEN j.due_at>now()-interval '7 days' ELSE j.due_at>now()-interval '2 days' END) AND CASE j.kind WHEN 'untouched' THEN s.untouched AND l.stage='New Lead' WHEN 'due_followup' THEN s.due_followup AND l.follow_up IS NOT NULL WHEN 'reminder' THEN s.reminder AND a.status='scheduled' AND a.revision=j.appointment_revision AND a.starts_at>now() AND (a.assigned_to=b.owner_id OR EXISTS(SELECT 1 FROM looma.members m WHERE m.business_id=j.business_id AND m.user_id=a.assigned_to)) WHEN 'after_visit' THEN s.after_visit AND a.status='completed' AND a.revision=j.appointment_revision WHEN 'quote_followup' THEN s.quote_followup AND l.stage='Quote Sent' ELSE false END;
 IF j.kind IN ('untouched','due_followup') THEN dest:=s.owner_email; ELSE dest:=l.email; SELECT r.email_hash INTO receipt_hash FROM looma.capture_receipts r WHERE r.lead_id=l.id AND r.business_id=j.business_id AND r.contact_consent IS TRUE; eligible:=eligible AND l.contact_consent IS TRUE AND receipt_hash IS NOT NULL; END IF;
 IF NOT coalesce(eligible,false) OR coalesce(dest,'') !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' OR (j.payload IS NOT NULL AND (j.payload->>'to'<>dest OR j.payload->>'from'<>sender)) THEN UPDATE looma.automation_jobs SET state='cancelled',reason='No longer eligible',payload=NULL,updated_at=now() WHERE id=jid; RETURN NULL; END IF;
 subj:=coalesce(s.templates->j.kind->>'subject',CASE j.kind WHEN 'untouched' THEN 'New enquiry needs attention' WHEN 'due_followup' THEN 'Follow-up due' WHEN 'reminder' THEN 'Appointment reminder' WHEN 'after_visit' THEN 'Following up on your appointment' ELSE 'Following up on your quote' END);
 body:=coalesce(s.templates->j.kind->>'body',CASE j.kind WHEN 'untouched' THEN 'Please review the new enquiry in Looma.' WHEN 'due_followup' THEN 'A lead follow-up is due. Open Looma to review it.' WHEN 'reminder' THEN 'Hello {{name}}, your appointment with {{business}} is scheduled for {{appointment}}.' WHEN 'after_visit' THEN 'Hello {{name}}, thank you for meeting with {{business}}. Please contact us with any questions.' ELSE 'Hello {{name}}, do you have any questions about your quote from {{business}}?' END);
 subj:=replace(replace(replace(subj,'{{name}}',l.name),'{{business}}',b.name),'{{appointment}}',timing); subj:=regexp_replace(subj,'[\r\n]+',' ','g');
 body:=replace(replace(replace(body,'{{name}}',l.name),'{{business}}',b.name),'{{appointment}}',timing);
 IF j.kind NOT IN ('untouched','due_followup') THEN body:=body||E'\n\n'||b.name||E'\nTo stop enquiry follow-ups, contact '||s.owner_email||'.'; END IF;
 p:=coalesce(j.payload,jsonb_build_object('from',sender,'to',dest,'subject',left(subj,200),'text',body,'reply_to',s.owner_email));
 UPDATE looma.automation_jobs SET payload=p,prepared_token=tok,attempts=attempts+1,first_attempt=coalesce(first_attempt,now()),updated_at=now() WHERE id=jid;
 RETURN p||jsonb_build_object('receipt_hash',receipt_hash); END $$;
CREATE FUNCTION looma.finish_automation(jid uuid,tok uuid,outcome text,provider text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ BEGIN
 IF outcome NOT IN ('sent','retry','failed','cancelled') THEN RAISE EXCEPTION 'Invalid outcome'; END IF;
 UPDATE looma.automation_jobs SET state=CASE WHEN outcome='sent' THEN 'sent' WHEN outcome='cancelled' THEN 'cancelled' WHEN outcome='retry' AND attempts<3 AND first_attempt>now()-interval '19 hours' THEN 'scheduled' ELSE 'failed' END, next_attempt=now()+interval '15 minutes'*greatest(attempts,1),provider_id=CASE WHEN outcome='sent' THEN left(provider,200) ELSE NULL END,reason=CASE WHEN outcome='sent' THEN NULL WHEN outcome='retry' THEN 'Temporary delivery error' WHEN outcome='cancelled' THEN 'Original consent email could not be verified' ELSE 'Delivery rejected' END,lease_token=NULL,lease_until=NULL,updated_at=now(),payload=CASE WHEN outcome IN ('sent','failed','cancelled') THEN NULL ELSE payload END WHERE id=jid AND lease_token=tok AND state='leased';
END $$;
REVOKE ALL ON FUNCTION looma.booking_member(uuid),looma.booking_team(uuid),looma.save_booking_settings(uuid,jsonb),looma.save_appointment(uuid,uuid,uuid,integer,text,text,text,timestamptz,timestamptz,text),looma.enqueue_automation(uuid,uuid,uuid,int,text,text,timestamptz),looma.queue_lead_events(),looma.queue_appointment_events(),looma.claim_automation(),looma.prepare_automation(uuid,uuid,text),looma.finish_automation(uuid,uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.booking_team(uuid),looma.save_booking_settings(uuid,jsonb),looma.save_appointment(uuid,uuid,uuid,integer,text,text,text,timestamptz,timestamptz,text) TO looma_runtime;
GRANT EXECUTE ON FUNCTION looma.claim_automation(),looma.prepare_automation(uuid,uuid,text),looma.finish_automation(uuid,uuid,text,text) TO looma_worker;
COMMIT;
