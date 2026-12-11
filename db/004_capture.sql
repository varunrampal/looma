-- Apply once, as original migration owner, after 003. No existing data deleted.
BEGIN;
CREATE ROLE looma_capture NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS;
GRANT USAGE ON SCHEMA looma TO looma_capture;
ALTER TABLE looma.leads ADD COLUMN source text NOT NULL DEFAULT 'Manual' CHECK(length(source)<=160), ADD COLUMN capture_form_id uuid, ADD COLUMN contact_consent boolean, ADD COLUMN marketing_consent boolean;
CREATE TABLE looma.capture_forms(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), business_id uuid NOT NULL REFERENCES looma.businesses(id),
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 120), description text NOT NULL CHECK(length(description)<=500),
 color text NOT NULL CHECK(color ~ '^#[0-9a-fA-F]{6}$'), services text[] NOT NULL CHECK(cardinality(services) BETWEEN 1 AND 20),
 ask_phone boolean NOT NULL DEFAULT true, ask_postal boolean NOT NULL DEFAULT true, ask_timing boolean NOT NULL DEFAULT true, ask_details boolean NOT NULL DEFAULT true,
 marketing_opt_in boolean NOT NULL DEFAULT false, privacy_url text NOT NULL DEFAULT '' CHECK(length(privacy_url)<=500),
 published boolean NOT NULL DEFAULT false, notify_email text NOT NULL, notify_owner boolean NOT NULL DEFAULT true, acknowledge boolean NOT NULL DEFAULT false,
 revision integer NOT NULL DEFAULT 1, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), duplicates integer NOT NULL DEFAULT 0);
ALTER TABLE looma.leads ADD CONSTRAINT leads_capture_form_fk FOREIGN KEY(capture_form_id) REFERENCES looma.capture_forms(id);
CREATE INDEX capture_forms_business ON looma.capture_forms(business_id);
ALTER TABLE looma.capture_forms ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.capture_forms FORCE ROW LEVEL SECURITY;
CREATE POLICY capture_form_owner ON looma.capture_forms FOR SELECT TO looma_runtime USING(looma.is_owner(business_id));
CREATE POLICY capture_form_definer ON looma.capture_forms FOR ALL TO CURRENT_USER USING(true) WITH CHECK(true);
GRANT SELECT ON looma.capture_forms TO looma_runtime;
CREATE TABLE looma.capture_receipts(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), form_id uuid NOT NULL REFERENCES looma.capture_forms(id), business_id uuid NOT NULL REFERENCES looma.businesses(id), lead_id uuid NOT NULL UNIQUE REFERENCES looma.leads(id),
 form_revision integer NOT NULL, contact_consent boolean NOT NULL, marketing_consent boolean NOT NULL, contact_text text NOT NULL, marketing_text text NOT NULL, privacy_url text NOT NULL,
 source text NOT NULL, campaign text NOT NULL, postal text NOT NULL, timing text NOT NULL,
 fingerprint text NOT NULL, email_hash text NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), owner_mail text NOT NULL, customer_mail text NOT NULL,
 CHECK(owner_mail IN ('pending','skipped','sent','failed')), CHECK(customer_mail IN ('pending','skipped','sent','failed')));
CREATE INDEX capture_receipt_form_time ON looma.capture_receipts(form_id,created_at DESC);
CREATE INDEX capture_receipt_dedupe ON looma.capture_receipts(form_id,fingerprint,created_at DESC);
CREATE INDEX capture_receipt_email ON looma.capture_receipts(form_id,email_hash,created_at DESC);
ALTER TABLE looma.capture_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.capture_receipts FORCE ROW LEVEL SECURITY;
CREATE POLICY capture_receipt_owner ON looma.capture_receipts FOR SELECT TO looma_runtime USING(looma.is_owner(business_id));
CREATE POLICY capture_receipt_definer ON looma.capture_receipts FOR ALL TO CURRENT_USER USING(true) WITH CHECK(true);
-- Do not grant fingerprints or email hashes to normal CRM sessions.
GRANT SELECT(id,form_id,business_id,lead_id,form_revision,contact_consent,marketing_consent,contact_text,marketing_text,privacy_url,source,campaign,postal,timing,created_at,owner_mail,customer_mail) ON looma.capture_receipts TO looma_runtime;
CREATE TABLE looma.capture_rate(bucket text NOT NULL, window_start timestamptz NOT NULL, hits integer NOT NULL, PRIMARY KEY(bucket,window_start));
ALTER TABLE looma.capture_rate ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.capture_rate FORCE ROW LEVEL SECURITY;
CREATE POLICY capture_rate_definer ON looma.capture_rate FOR ALL TO CURRENT_USER USING(true) WITH CHECK(true);
-- The migration owner may insert only through trusted code; public role has no table grants.
CREATE POLICY capture_definer_insert ON looma.leads FOR INSERT TO CURRENT_USER WITH CHECK(looma.actor() LIKE 'public-form:%' AND stage='New Lead' AND capture_form_id IS NOT NULL);
CREATE FUNCTION looma.save_capture_form(fid uuid,bid uuid,cfg jsonb,expected_revision integer) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE result uuid; sv text[]; addr text:=looma.actor_email();
BEGIN
 IF NOT looma.is_owner(bid) OR addr IS NULL THEN RAISE EXCEPTION 'Owner permission required'; END IF;
 SELECT array_agg(value) INTO sv FROM jsonb_array_elements_text(cfg->'services');
 IF sv IS NULL OR cardinality(sv)>20 OR EXISTS(SELECT 1 FROM unnest(sv) s WHERE length(btrim(s)) NOT BETWEEN 1 AND 120) THEN RAISE EXCEPTION 'Invalid services'; END IF;
 IF length(cfg->>'privacyUrl')>0 AND cfg->>'privacyUrl' !~ '^https://' THEN RAISE EXCEPTION 'Invalid privacy URL'; END IF;
 IF (cfg->>'published')::boolean AND coalesce(cfg->>'privacyUrl','')='' THEN RAISE EXCEPTION 'Privacy URL required'; END IF;
 IF fid IS NULL THEN
  INSERT INTO looma.capture_forms(business_id,title,description,color,services,ask_phone,ask_postal,ask_timing,ask_details,marketing_opt_in,privacy_url,published,notify_email,notify_owner,acknowledge)
  VALUES(bid,cfg->>'title',cfg->>'description',cfg->>'color',sv,(cfg->>'askPhone')::boolean,(cfg->>'askPostal')::boolean,(cfg->>'askTiming')::boolean,(cfg->>'askDetails')::boolean,(cfg->>'marketingOptIn')::boolean,cfg->>'privacyUrl',(cfg->>'published')::boolean,addr,(cfg->>'notifyOwner')::boolean,(cfg->>'acknowledge')::boolean) RETURNING id INTO result;
 ELSE
  UPDATE looma.capture_forms SET title=cfg->>'title',description=cfg->>'description',color=cfg->>'color',services=sv,ask_phone=(cfg->>'askPhone')::boolean,ask_postal=(cfg->>'askPostal')::boolean,ask_timing=(cfg->>'askTiming')::boolean,ask_details=(cfg->>'askDetails')::boolean,marketing_opt_in=(cfg->>'marketingOptIn')::boolean,privacy_url=cfg->>'privacyUrl',published=(cfg->>'published')::boolean,notify_email=addr,notify_owner=(cfg->>'notifyOwner')::boolean,acknowledge=(cfg->>'acknowledge')::boolean,revision=revision+1,updated_at=now() WHERE id=fid AND business_id=bid AND revision=expected_revision RETURNING id INTO result;
  IF NOT FOUND THEN RAISE EXCEPTION 'Form changed or unavailable'; END IF;
 END IF;
 RETURN result;
END $$;
CREATE FUNCTION looma.public_capture_form(fid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
 SELECT jsonb_build_object('id',f.id,'businessName',b.name,'title',f.title,'description',f.description,'color',f.color,'services',f.services,'askPhone',f.ask_phone,'askPostal',f.ask_postal,'askTiming',f.ask_timing,'askDetails',f.ask_details,'marketingOptIn',f.marketing_opt_in,'privacyUrl',f.privacy_url,'revision',f.revision) FROM looma.capture_forms f JOIN looma.businesses b ON b.id=f.business_id WHERE f.id=fid AND f.published
$$;
-- Serialized, durable quotas across serverless instances. Counts valid CAPTCHA submissions, including duplicates.
CREATE FUNCTION looma.capture_bucket(k text,w timestamptz,lim integer) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE n integer;
BEGIN
 INSERT INTO looma.capture_rate(bucket,window_start,hits) VALUES(k,w,1) ON CONFLICT(bucket,window_start) DO UPDATE SET hits=looma.capture_rate.hits+1 WHERE looma.capture_rate.hits<lim RETURNING hits INTO n;
 RETURN n IS NOT NULL;
END $$;
CREATE FUNCTION looma.submit_capture(fid uuid, ver integer, payload jsonb, iphash text, fp text, eh text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE f looma.capture_forms%ROWTYPE; lid uuid:=gen_random_uuid(); rid uuid; customer_status text; owner_status text; src text; contact_ok boolean; marketing_ok boolean; nameval text; emailval text; svc text; phoneval text; postalval text; timingval text; detailsval text; camp text;
BEGIN
 SELECT * INTO f FROM looma.capture_forms WHERE id=fid AND published FOR UPDATE;
 IF NOT FOUND OR f.revision<>ver THEN RETURN jsonb_build_object('status','unavailable'); END IF;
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
 INSERT INTO looma.capture_receipts(form_id,business_id,lead_id,form_revision,contact_consent,marketing_consent,contact_text,marketing_text,privacy_url,source,campaign,postal,timing,fingerprint,email_hash,owner_mail,customer_mail)
 VALUES(fid,f.business_id,lid,ver,contact_ok,marketing_ok,'I agree to be contacted about this enquiry.','I agree to receive optional marketing messages.',f.privacy_url,src,camp,postalval,timingval,fp,eh,owner_status,customer_status) RETURNING id INTO rid;
 RETURN jsonb_build_object('status','created','receiptId',rid,'ownerEmail',CASE WHEN owner_status='pending' THEN f.notify_email END,'customerEmail',CASE WHEN customer_status='pending' THEN emailval END);
END $$;
CREATE FUNCTION looma.capture_mail_result(rid uuid,kind text,outcome text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
BEGIN
 IF outcome NOT IN ('sent','failed','skipped') THEN RAISE EXCEPTION 'Invalid outcome'; END IF;
 IF kind='owner' THEN UPDATE looma.capture_receipts SET owner_mail=outcome WHERE id=rid AND owner_mail='pending';
 ELSIF kind='customer' THEN UPDATE looma.capture_receipts SET customer_mail=outcome WHERE id=rid AND customer_mail='pending'; ELSE RAISE EXCEPTION 'Invalid kind'; END IF;
END $$;
-- Only owners can record withdrawal; original receipts remain unchanged. No API can turn consent back on.
CREATE POLICY capture_definer_owner_read ON looma.leads FOR SELECT TO CURRENT_USER USING(looma.is_owner(business_id));
CREATE POLICY capture_definer_owner_update ON looma.leads FOR UPDATE TO CURRENT_USER USING(looma.is_owner(business_id)) WITH CHECK(looma.is_owner(business_id));
CREATE FUNCTION looma.withdraw_capture_consent(bid uuid,lid uuid,kind text,expected_revision integer) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
BEGIN
 IF NOT looma.is_owner(bid) OR kind NOT IN ('contact','marketing') THEN RAISE EXCEPTION 'Owner permission required'; END IF;
 IF kind='contact' THEN
  UPDATE looma.leads SET contact_consent=false,marketing_consent=false WHERE id=lid AND business_id=bid AND capture_form_id IS NOT NULL AND revision=expected_revision AND contact_consent IS TRUE;
 ELSE
  UPDATE looma.leads SET marketing_consent=false WHERE id=lid AND business_id=bid AND capture_form_id IS NOT NULL AND revision=expected_revision AND marketing_consent IS TRUE;
 END IF;
 IF NOT FOUND THEN RAISE EXCEPTION 'Lead changed or unavailable'; END IF;
END $$;
REVOKE ALL ON FUNCTION looma.withdraw_capture_consent(uuid,uuid,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.withdraw_capture_consent(uuid,uuid,text,integer) TO looma_runtime;
REVOKE ALL ON FUNCTION looma.save_capture_form(uuid,uuid,jsonb,integer),looma.public_capture_form(uuid),looma.capture_bucket(text,timestamptz,integer),looma.submit_capture(uuid,integer,jsonb,text,text,text),looma.capture_mail_result(uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.save_capture_form(uuid,uuid,jsonb,integer) TO looma_runtime;
GRANT EXECUTE ON FUNCTION looma.public_capture_form(uuid),looma.submit_capture(uuid,integer,jsonb,text,text,text),looma.capture_mail_result(uuid,text,text) TO looma_capture;
COMMIT;
