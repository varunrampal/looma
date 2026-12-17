-- Apply once after 007, as original migration owner. Existing owners retain access.
BEGIN;
CREATE TABLE looma.account_entitlements (
 owner_id text PRIMARY KEY, plan text NOT NULL CHECK(plan IN ('trial','starter','professional','premium','legacy')), trial_started_at timestamptz, trial_ends_at timestamptz, suspended boolean NOT NULL DEFAULT false,
 CHECK(plan<>'trial' OR (trial_started_at IS NOT NULL AND trial_ends_at>trial_started_at)));
CREATE TABLE looma.entitlement_audit(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), owner_id text NOT NULL, changed_at timestamptz NOT NULL DEFAULT now(), administrator text NOT NULL, old_state jsonb NOT NULL, new_state jsonb NOT NULL, reason text NOT NULL);
ALTER TABLE looma.account_entitlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.account_entitlements FORCE ROW LEVEL SECURITY;
ALTER TABLE looma.entitlement_audit ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.entitlement_audit FORCE ROW LEVEL SECURITY;
CREATE POLICY entitlement_admin ON looma.account_entitlements FOR ALL TO CURRENT_USER USING(true) WITH CHECK(true);
CREATE POLICY entitlement_audit_admin ON looma.entitlement_audit FOR ALL TO CURRENT_USER USING(true) WITH CHECK(true);
INSERT INTO looma.account_entitlements(owner_id,plan) SELECT DISTINCT owner_id,'legacy' FROM looma.businesses;
CREATE FUNCTION looma.company_limit(p text) RETURNS integer LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$ SELECT CASE p WHEN 'trial' THEN 1 WHEN 'starter' THEN 2 WHEN 'professional' THEN 4 WHEN 'premium' THEN 6 ELSE 0 END $$;
CREATE FUNCTION looma.company_active(bid uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ SELECT coalesce((SELECT NOT e.suspended AND (e.plan<>'trial' OR e.trial_ends_at>statement_timestamp()) FROM looma.businesses b JOIN looma.account_entitlements e ON e.owner_id=b.owner_id WHERE b.id=bid),false) $$;
CREATE FUNCTION looma.account_status() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ SELECT jsonb_build_object('plan',coalesce(e.plan,'trial'),'endsAt',e.trial_ends_at,'active',coalesce(NOT e.suspended AND (e.plan<>'trial' OR e.trial_ends_at>statement_timestamp()),true),'limit',looma.company_limit(coalesce(e.plan,'trial')),'used',(SELECT count(*) FROM looma.businesses WHERE owner_id=looma.actor())) FROM (SELECT looma.actor() AS actor) a LEFT JOIN looma.account_entitlements e ON e.owner_id=a.actor WHERE a.actor IS NOT NULL $$;
CREATE FUNCTION looma.company_access(bid uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ SELECT CASE WHEN looma.booking_member(bid) THEN looma.company_active(bid) ELSE false END $$;
CREATE FUNCTION looma.guard_company_create() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ DECLARE e looma.account_entitlements%ROWTYPE; BEGIN
 INSERT INTO looma.account_entitlements(owner_id,plan,trial_started_at,trial_ends_at) VALUES(NEW.owner_id,'trial',statement_timestamp(),statement_timestamp()+interval '336 hours') ON CONFLICT(owner_id) DO NOTHING;
 SELECT * INTO e FROM looma.account_entitlements WHERE owner_id=NEW.owner_id FOR UPDATE;
 IF e.suspended OR (e.plan='trial' AND e.trial_ends_at<=statement_timestamp()) THEN RAISE EXCEPTION 'Company subscription inactive' USING ERRCODE='P0031'; END IF;
 IF (SELECT count(*) FROM looma.businesses WHERE owner_id=NEW.owner_id)>=looma.company_limit(e.plan) THEN RAISE EXCEPTION 'Company limit reached' USING ERRCODE='P0032'; END IF;
 RETURN NEW; END $$;
CREATE TRIGGER entitlement_create BEFORE INSERT ON looma.businesses FOR EACH ROW EXECUTE FUNCTION looma.guard_company_create();
-- Existing data is readable. Privacy withdrawal and staff removal remain available.
CREATE FUNCTION looma.guard_company_write() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ DECLARE bid uuid; BEGIN
 IF TG_TABLE_NAME='businesses' THEN bid:=NEW.id;
 ELSIF TG_TABLE_NAME='lead_reviews' THEN SELECT business_id INTO bid FROM looma.leads WHERE id=NEW.lead_id;
 ELSE bid:=NEW.business_id; END IF;
 IF looma.company_active(bid) THEN RETURN NEW; END IF;
 IF TG_TABLE_NAME='leads' AND TG_OP='UPDATE' THEN
  IF (to_jsonb(NEW)-ARRAY['contact_consent','marketing_consent'])=(to_jsonb(OLD)-ARRAY['contact_consent','marketing_consent']) AND (NEW.contact_consent IS NOT DISTINCT FROM OLD.contact_consent OR NEW.contact_consent IS FALSE) AND (NEW.marketing_consent IS NOT DISTINCT FROM OLD.marketing_consent OR NEW.marketing_consent IS FALSE) THEN RETURN NEW; END IF;
 END IF;
 RAISE EXCEPTION 'Company subscription inactive' USING ERRCODE='P0031'; END $$;
CREATE TRIGGER aa_entitlement_leads BEFORE INSERT OR UPDATE ON looma.leads FOR EACH ROW EXECUTE FUNCTION looma.guard_company_write();
CREATE TRIGGER aa_entitlement_business BEFORE UPDATE ON looma.businesses FOR EACH ROW EXECUTE FUNCTION looma.guard_company_write();
CREATE TRIGGER aa_entitlement_appointments BEFORE INSERT OR UPDATE ON looma.appointments FOR EACH ROW EXECUTE FUNCTION looma.guard_company_write();
CREATE TRIGGER aa_entitlement_settings BEFORE INSERT OR UPDATE ON looma.booking_settings FOR EACH ROW EXECUTE FUNCTION looma.guard_company_write();
CREATE TRIGGER aa_entitlement_forms BEFORE INSERT OR UPDATE ON looma.capture_forms FOR EACH ROW EXECUTE FUNCTION looma.guard_company_write();
CREATE TRIGGER aa_entitlement_reviews BEFORE INSERT ON looma.lead_reviews FOR EACH ROW EXECUTE FUNCTION looma.guard_company_write();
CREATE TRIGGER aa_entitlement_members BEFORE INSERT OR UPDATE ON looma.members FOR EACH ROW EXECUTE FUNCTION looma.guard_company_write();
-- Platform administrator only. Reject downgrades that would exceed the new allowance.
CREATE FUNCTION looma.admin_entitlement(target text,new_plan text,new_end timestamptz,blocked boolean,why text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$ DECLARE before_state looma.account_entitlements%ROWTYPE; after_state looma.account_entitlements%ROWTYPE; BEGIN
 IF new_plan NOT IN ('trial','starter','professional','premium','legacy') OR blocked IS NULL OR coalesce(length(btrim(why)),0)<3 THEN RAISE EXCEPTION 'Invalid entitlement change'; END IF;
 SELECT * INTO before_state FROM looma.account_entitlements WHERE owner_id=target FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'Account unavailable'; END IF;
 IF new_plan<>'legacy' AND (SELECT count(*) FROM looma.businesses WHERE owner_id=target)>looma.company_limit(new_plan) THEN RAISE EXCEPTION 'Too many companies for this plan'; END IF;
 IF new_plan='trial' AND (before_state.trial_started_at IS NULL OR new_end IS NULL OR new_end<=before_state.trial_started_at) THEN RAISE EXCEPTION 'Invalid trial extension'; END IF;
 UPDATE looma.account_entitlements SET plan=new_plan,trial_ends_at=CASE WHEN new_plan='trial' THEN new_end ELSE trial_ends_at END,suspended=blocked WHERE owner_id=target RETURNING * INTO after_state;
 INSERT INTO looma.entitlement_audit(owner_id,administrator,old_state,new_state,reason) VALUES(target,session_user,to_jsonb(before_state),to_jsonb(after_state),left(why,500)); END $$;
REVOKE ALL ON FUNCTION looma.company_limit(text),looma.company_active(uuid),looma.account_status(),looma.company_access(uuid),looma.guard_company_create(),looma.guard_company_write(),looma.admin_entitlement(text,text,timestamptz,boolean,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.account_status(),looma.company_access(uuid) TO looma_runtime;
CREATE OR REPLACE FUNCTION looma.public_capture_form(fid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
 SELECT jsonb_build_object('id',f.id,'businessName',b.name,'title',f.title,'description',f.description,'color',f.color,'services',f.services,'askPhone',f.ask_phone,'askPostal',f.ask_postal,'askTiming',f.ask_timing,'askDetails',f.ask_details,'marketingOptIn',f.marketing_opt_in,'privacyUrl',f.privacy_url,'privacyNotice',CASE WHEN f.privacy_url='' THEN looma.builtin_privacy_notice(b.name,f.privacy_contact,f.marketing_opt_in) END,'revision',f.revision) FROM looma.capture_forms f JOIN looma.businesses b ON b.id=f.business_id WHERE f.id=fid AND f.published AND looma.company_active(f.business_id)
$$;
CREATE OR REPLACE FUNCTION looma.submit_capture(fid uuid, ver integer, payload jsonb, iphash text, fp text, eh text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE f looma.capture_forms%ROWTYPE; lid uuid:=gen_random_uuid(); rid uuid; customer_status text; owner_status text; src text; contact_ok boolean; marketing_ok boolean; nameval text; emailval text; svc text; phoneval text; postalval text; timingval text; detailsval text; camp text;
BEGIN
 SELECT * INTO f FROM looma.capture_forms WHERE id=fid AND published FOR UPDATE;
 IF NOT FOUND OR f.revision<>ver OR NOT looma.company_active(f.business_id) THEN RETURN jsonb_build_object('status','unavailable'); END IF;
 IF iphash IS NULL OR fp IS NULL OR eh IS NULL OR iphash !~ '^[a-f0-9]{64}$' OR fp !~ '^[a-f0-9]{64}$' OR eh !~ '^[a-f0-9]{64}$' THEN RETURN jsonb_build_object('status','invalid'); END IF;
 nameval:=btrim(payload->>'name'); emailval:=lower(btrim(payload->>'email')); svc:=payload->>'service';
 phoneval:=CASE WHEN f.ask_phone THEN coalesce(payload->>'phone','') ELSE '' END;
 postalval:=CASE WHEN f.ask_postal THEN coalesce(payload->>'postal','') ELSE '' END;
 timingval:=CASE WHEN f.ask_timing THEN coalesce(payload->>'timing','') ELSE '' END;
 detailsval:=CASE WHEN f.ask_details THEN coalesce(payload->>'details','') ELSE '' END;
 src:=coalesce(nullif(payload->>'source',''),'Hosted form'); camp:=coalesce(payload->>'campaign','');
 contact_ok:=coalesce((payload->>'contactConsent')::boolean,false); marketing_ok:=f.marketing_opt_in AND coalesce((payload->>'marketingConsent')::boolean,false);
 IF nameval IS NULL OR length(nameval) NOT BETWEEN 1 AND 120 OR emailval IS NULL OR length(emailval)>254 OR emailval !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' OR svc IS NULL OR NOT(svc=ANY(f.services)) OR length(phoneval)>50 OR length(postalval)>20 OR length(timingval)>120 OR length(detailsval)>3000 OR length(src)>160 OR length(camp)>120 OR NOT contact_ok THEN RETURN jsonb_build_object('status','invalid'); END IF;
 -- Lock order: form row, global hour, form hour, IP window. Return rather than raise to commit quota counts.
 IF NOT looma.capture_bucket('global',date_trunc('hour',now()),1000) THEN RETURN jsonb_build_object('status','limited'); END IF;
 IF NOT looma.capture_bucket('form:'||fid,date_trunc('hour',now()),100) THEN RETURN jsonb_build_object('status','limited'); END IF;
 IF NOT looma.capture_bucket('ip:'||fid||':'||iphash,to_timestamp(floor(extract(epoch FROM now())/600)*600),10) THEN RETURN jsonb_build_object('status','limited'); END IF;
 DELETE FROM looma.capture_rate WHERE window_start<now()-interval '2 days';
 IF EXISTS(SELECT 1 FROM looma.capture_receipts WHERE form_id=fid AND fingerprint=fp AND created_at>now()-interval '10 minutes') THEN
 UPDATE looma.capture_forms SET duplicates=duplicates+1 WHERE id=fid; RETURN jsonb_build_object('status','duplicate'); END IF;
 owner_status:=CASE WHEN f.notify_owner THEN 'pending' ELSE 'skipped' END;
 customer_status:=CASE WHEN f.acknowledge AND contact_ok AND NOT EXISTS(SELECT 1 FROM looma.capture_receipts WHERE form_id=fid AND email_hash=eh AND customer_mail<>'skipped' AND created_at>now()-interval '1 day') THEN 'pending' ELSE 'skipped' END;
 -- Shared daily email cap (lead capture still succeeds when exhausted).
 IF owner_status='pending' AND NOT looma.capture_bucket('mail-global',date_trunc('day',now()),100) THEN owner_status:='skipped'; END IF;
 IF customer_status='pending' AND NOT looma.capture_bucket('mail-global',date_trunc('day',now()),100) THEN customer_status:='skipped'; END IF;
 PERFORM set_config('looma.actor','public-form:'||fid,true);
 INSERT INTO looma.leads(id,business_id,name,service,email,phone,notes,source,capture_form_id,contact_consent,marketing_consent) VALUES(lid,f.business_id,nameval,svc,emailval,phoneval,concat_ws(E'\n',nullif(detailsval,''),CASE WHEN postalval<>'' THEN 'Postal / ZIP: '||postalval END,CASE WHEN timingval<>'' THEN 'Timing: '||timingval END),src,fid,contact_ok,marketing_ok);
 INSERT INTO looma.capture_receipts(form_id,business_id,lead_id,form_revision,contact_consent,marketing_consent,contact_text,marketing_text,privacy_url,privacy_notice,source,campaign,postal,timing,fingerprint,email_hash,owner_mail,customer_mail)
 VALUES(fid,f.business_id,lid,ver,contact_ok,marketing_ok,'I agree to be contacted about this enquiry.','I agree to receive optional marketing messages.',f.privacy_url,CASE WHEN f.privacy_url='' THEN looma.builtin_privacy_notice((SELECT name FROM looma.businesses WHERE id=f.business_id),f.privacy_contact,f.marketing_opt_in) END,src,camp,postalval,timingval,fp,eh,owner_status,customer_status) RETURNING id INTO rid;
 RETURN jsonb_build_object('status','created','receiptId',rid,'ownerEmail',CASE WHEN owner_status='pending' THEN f.notify_email END,'customerEmail',CASE WHEN customer_status='pending' THEN emailval END);
END $$;
CREATE OR REPLACE FUNCTION looma.prepare_automation(jid uuid,tok uuid,sender text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE j looma.automation_jobs%ROWTYPE; l looma.leads%ROWTYPE; a looma.appointments%ROWTYPE; s looma.booking_settings%ROWTYPE; b looma.businesses%ROWTYPE; dest text; subj text; body text; timing text:=''; p jsonb; eligible boolean; receipt_hash text;
BEGIN
 SELECT * INTO j FROM looma.automation_jobs WHERE id=jid AND lease_token=tok AND state='leased' AND lease_until>now() FOR UPDATE; IF NOT FOUND OR j.prepared_token=tok THEN RETURN NULL; END IF;
 SELECT * INTO l FROM looma.leads WHERE id=j.lead_id AND business_id=j.business_id;
 SELECT * INTO s FROM looma.booking_settings WHERE business_id=j.business_id; SELECT * INTO b FROM looma.businesses WHERE id=j.business_id;
 IF j.appointment_id IS NOT NULL THEN SELECT * INTO a FROM looma.appointments WHERE id=j.appointment_id AND business_id=j.business_id; timing:=to_char(a.starts_at AT TIME ZONE b.timezone,'Mon DD, YYYY HH12:MI AM')||' ('||b.timezone||')'; END IF;
 eligible:=looma.company_active(j.business_id) AND coalesce(s.enabled,false) AND l.id IS NOT NULL AND l.archived_at IS NULL AND l.stage NOT IN ('Won','Lost') AND (CASE WHEN j.kind IN ('untouched','due_followup') THEN j.due_at>now()-interval '7 days' ELSE j.due_at>now()-interval '2 days' END) AND CASE j.kind WHEN 'untouched' THEN s.untouched AND l.stage='New Lead' WHEN 'due_followup' THEN s.due_followup AND l.follow_up IS NOT NULL WHEN 'reminder' THEN s.reminder AND a.status='scheduled' AND a.revision=j.appointment_revision AND a.starts_at>now() AND (a.assigned_to=b.owner_id OR EXISTS(SELECT 1 FROM looma.members m WHERE m.business_id=j.business_id AND m.user_id=a.assigned_to)) WHEN 'after_visit' THEN s.after_visit AND a.status='completed' AND a.revision=j.appointment_revision WHEN 'quote_followup' THEN s.quote_followup AND l.stage='Quote Sent' ELSE false END;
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
CREATE OR REPLACE FUNCTION looma.issue_invite(bid uuid, recipient text, access_role text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE result uuid; prior looma.invitations%ROWTYPE;
BEGIN
 IF NOT looma.company_active(bid) THEN RAISE EXCEPTION 'Company subscription inactive' USING ERRCODE='P0031'; END IF;
 IF NOT looma.is_owner(bid) OR looma.actor_email() IS NULL THEN RAISE EXCEPTION 'Owner permission required'; END IF;
 IF recipient=looma.actor_email() THEN RAISE EXCEPTION 'Cannot invite yourself'; END IF;
 IF access_role NOT IN ('staff','manager') OR recipient IS NULL OR length(recipient)>254 OR recipient<>lower(btrim(recipient)) OR recipient !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN RAISE EXCEPTION 'Invalid invitation'; END IF;
 -- Serialize issuance per business for rate checks and concurrent resend.
 PERFORM pg_advisory_xact_lock(hashtextextended(bid::text,0));
 SELECT * INTO prior FROM looma.invitations WHERE business_id=bid AND email=recipient;
 IF prior.accepted_by IS NOT NULL AND EXISTS(SELECT 1 FROM looma.members WHERE business_id=bid AND user_id=prior.accepted_by) THEN RAISE EXCEPTION 'Already a team member'; END IF;
 IF prior.created_at>now()-interval '60 seconds' THEN RAISE EXCEPTION 'Wait one minute before resending'; END IF;
 IF (SELECT count(*) FROM looma.invite_send_log WHERE business_id=bid AND created_at>now()-interval '1 day')>=25 THEN RAISE EXCEPTION 'Daily invitation limit reached'; END IF;
 INSERT INTO looma.invitations(business_id,email,role) VALUES(bid,recipient,access_role)
 ON CONFLICT(business_id,email) DO UPDATE SET role=excluded.role,created_at=now(),expires_at=now()+interval '7 days',accepted_at=NULL,accepted_by=NULL,revoked_at=NULL RETURNING id INTO result;
 INSERT INTO looma.invite_send_log(business_id) VALUES(bid);
 RETURN result;
END $$;
COMMIT;
