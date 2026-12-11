-- Apply once after 004, as original migration owner. Existing forms and receipts remain unchanged.
BEGIN;
ALTER TABLE looma.capture_forms ADD COLUMN privacy_contact text NOT NULL DEFAULT '' CHECK(length(privacy_contact)<=254);
ALTER TABLE looma.capture_receipts ADD COLUMN privacy_notice text;
GRANT SELECT(privacy_notice) ON looma.capture_receipts TO looma_runtime;
CREATE FUNCTION looma.builtin_privacy_notice(business_name text, contact_email text, marketing boolean) RETURNS text LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT 'Privacy notice (version 1) — '||business_name||E'\n\n'||
 'When you send an enquiry, this business receives the information you enter, including your contact details and project information, to respond, arrange services and manage your enquiry. Looma provides the form and CRM; its hosting, database, spam prevention and email service providers may process information to operate these services. Information may be processed outside your country.'||E'\n\n'||
 CASE WHEN marketing THEN 'Marketing messages are optional and require separate permission. You may withdraw that permission.' ELSE 'This form does not request marketing permission.' END||E'\n\n'||
 'The business is responsible for its handling of your information, including retention and any further sharing. To ask about retention, request access or correction, or withdraw consent, contact the business at '||contact_email||'.';
$$;
REVOKE ALL ON FUNCTION looma.builtin_privacy_notice(text,text,boolean) FROM PUBLIC;
CREATE OR REPLACE FUNCTION looma.save_capture_form(fid uuid,bid uuid,cfg jsonb,expected_revision integer) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE result uuid; sv text[]; addr text:=looma.actor_email(); contact_addr text:=btrim(coalesce(cfg->>'privacyContact',''));
BEGIN
 IF NOT looma.is_owner(bid) OR addr IS NULL THEN RAISE EXCEPTION 'Owner permission required'; END IF;
 SELECT array_agg(value) INTO sv FROM jsonb_array_elements_text(cfg->'services');
 IF sv IS NULL OR cardinality(sv)>20 OR EXISTS(SELECT 1 FROM unnest(sv) s WHERE length(btrim(s)) NOT BETWEEN 1 AND 120) THEN RAISE EXCEPTION 'Invalid services'; END IF;
 IF length(cfg->>'privacyUrl')>0 AND cfg->>'privacyUrl' !~ '^https://' THEN RAISE EXCEPTION 'Invalid privacy URL'; END IF;
 IF coalesce(cfg->>'privacyUrl','')='' AND (cfg->>'published')::boolean AND (coalesce((cfg->>'privacyApproved')::boolean,false) IS NOT TRUE OR length(contact_addr)>254 OR contact_addr !~ '^[^[:space:]@,<>]+@[^[:space:]@,<>]+\.[^[:space:]@,<>]+$') THEN RAISE EXCEPTION 'Review the built-in notice and confirm a public contact email'; END IF;
 IF fid IS NULL THEN
  INSERT INTO looma.capture_forms(business_id,title,description,color,services,ask_phone,ask_postal,ask_timing,ask_details,marketing_opt_in,privacy_url,privacy_contact,published,notify_email,notify_owner,acknowledge)
  VALUES(bid,cfg->>'title',cfg->>'description',cfg->>'color',sv,(cfg->>'askPhone')::boolean,(cfg->>'askPostal')::boolean,(cfg->>'askTiming')::boolean,(cfg->>'askDetails')::boolean,(cfg->>'marketingOptIn')::boolean,coalesce(cfg->>'privacyUrl',''),contact_addr,(cfg->>'published')::boolean,addr,(cfg->>'notifyOwner')::boolean,(cfg->>'acknowledge')::boolean) RETURNING id INTO result;
 ELSE
  UPDATE looma.capture_forms SET title=cfg->>'title',description=cfg->>'description',color=cfg->>'color',services=sv,ask_phone=(cfg->>'askPhone')::boolean,ask_postal=(cfg->>'askPostal')::boolean,ask_timing=(cfg->>'askTiming')::boolean,ask_details=(cfg->>'askDetails')::boolean,marketing_opt_in=(cfg->>'marketingOptIn')::boolean,privacy_url=coalesce(cfg->>'privacyUrl',''),privacy_contact=contact_addr,published=(cfg->>'published')::boolean,notify_email=addr,notify_owner=(cfg->>'notifyOwner')::boolean,acknowledge=(cfg->>'acknowledge')::boolean,revision=revision+1,updated_at=now() WHERE id=fid AND business_id=bid AND revision=expected_revision RETURNING id INTO result;
  IF NOT FOUND THEN RAISE EXCEPTION 'Form changed or unavailable'; END IF;
 END IF;
 RETURN result;
END $$;
CREATE OR REPLACE FUNCTION looma.public_capture_form(fid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
 SELECT jsonb_build_object('id',f.id,'businessName',b.name,'title',f.title,'description',f.description,'color',f.color,'services',f.services,'askPhone',f.ask_phone,'askPostal',f.ask_postal,'askTiming',f.ask_timing,'askDetails',f.ask_details,'marketingOptIn',f.marketing_opt_in,'privacyUrl',f.privacy_url,'privacyNotice',CASE WHEN f.privacy_url='' THEN looma.builtin_privacy_notice(b.name,f.privacy_contact,f.marketing_opt_in) END,'revision',f.revision) FROM looma.capture_forms f JOIN looma.businesses b ON b.id=f.business_id WHERE f.id=fid AND f.published
$$;
CREATE OR REPLACE FUNCTION looma.submit_capture(fid uuid, ver integer, payload jsonb, iphash text, fp text, eh text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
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
 INSERT INTO looma.capture_receipts(form_id,business_id,lead_id,form_revision,contact_consent,marketing_consent,contact_text,marketing_text,privacy_url,privacy_notice,source,campaign,postal,timing,fingerprint,email_hash,owner_mail,customer_mail)
 VALUES(fid,f.business_id,lid,ver,contact_ok,marketing_ok,'I agree to be contacted about this enquiry.','I agree to receive optional marketing messages.',f.privacy_url,CASE WHEN f.privacy_url='' THEN looma.builtin_privacy_notice((SELECT name FROM looma.businesses WHERE id=f.business_id),f.privacy_contact,f.marketing_opt_in) END,src,camp,postalval,timingval,fp,eh,owner_status,customer_status) RETURNING id INTO rid;
 RETURN jsonb_build_object('status','created','receiptId',rid,'ownerEmail',CASE WHEN owner_status='pending' THEN f.notify_email END,'customerEmail',CASE WHEN customer_status='pending' THEN emailval END);
END $$;
COMMIT;
