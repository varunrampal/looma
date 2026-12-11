-- Development only. Run as original migration owner able to SET ROLE both restricted roles.
-- All test rows and counters roll back. Run on a quiet test branch; no external emails are sent.
BEGIN;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','capture-test-owner-a',true),set_config('looma.email','owner-a@example.test',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('a2020000-0000-4000-8000-000000000001','capture-test-owner-a','Capture Test A');
SELECT set_config('looma.test_config','{"title":"Request a quote","description":"Test","color":"#166b57","services":["Roofing"],"askPhone":true,"askPostal":true,"askTiming":true,"askDetails":true,"marketingOptIn":true,"privacyUrl":"","privacyContact":"public@example.test","privacyApproved":true,"published":true,"notifyOwner":true,"acknowledge":true}',true);
SELECT set_config('looma.test_form',looma.save_capture_form(NULL,'a2020000-0000-4000-8000-000000000001',current_setting('looma.test_config')::jsonb,0)::text,true);
SELECT set_config('looma.test_draft',looma.save_capture_form(NULL,'a2020000-0000-4000-8000-000000000001',current_setting('looma.test_config')::jsonb||'{"published":false}'::jsonb,0)::text,true);
SELECT set_config('looma.test_invite',looma.issue_invite('a2020000-0000-4000-8000-000000000001','staff@example.test','staff')::text,true);
SELECT set_config('looma.actor','capture-test-staff',true),set_config('looma.email','staff@example.test',true);
SELECT looma.accept_invite(current_setting('looma.test_invite')::uuid);
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM looma.capture_forms WHERE business_id='a2020000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Staff form settings leak'; END IF;
 BEGIN PERFORM looma.save_capture_form(NULL,'a2020000-0000-4000-8000-000000000001',current_setting('looma.test_config')::jsonb,0); RAISE EXCEPTION 'Staff publish succeeded' USING ERRCODE='XX000'; EXCEPTION WHEN raise_exception THEN NULL; END;
END $$;
SELECT set_config('looma.actor','capture-test-owner-b',true),set_config('looma.email','owner-b@example.test',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('b2020000-0000-4000-8000-000000000001','capture-test-owner-b','Capture Test B');
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM looma.capture_forms WHERE id=current_setting('looma.test_form')::uuid) THEN RAISE EXCEPTION 'Other owner can see forms'; END IF;
 BEGIN PERFORM looma.save_capture_form(current_setting('looma.test_form')::uuid,'a2020000-0000-4000-8000-000000000001',current_setting('looma.test_config')::jsonb,1); RAISE EXCEPTION 'Cross-tenant edit succeeded' USING ERRCODE='XX000'; EXCEPTION WHEN raise_exception THEN NULL; END;
 BEGIN PERFORM looma.public_capture_form(current_setting('looma.test_form')::uuid); RAISE EXCEPTION 'Runtime can invoke public role function'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE looma_capture;
SELECT set_config('looma.actor','',true),set_config('looma.email','',true);
SELECT set_config('looma.test_payload','{"name":"Fictional visitor","email":"visitor@example.test","service":"Roofing","contactConsent":true,"marketingConsent":false,"source":"Website embed","campaign":"spring","phone":"5550100","postal":"V0V 0V0","timing":"Next week","details":"Test only","businessId":"b2020000-0000-4000-8000-000000000001"}',true);
DO $$ DECLARE f uuid:=current_setting('looma.test_form')::uuid; p jsonb:=current_setting('looma.test_payload')::jsonb; res jsonb; pub jsonb; i integer; BEGIN
 IF has_table_privilege(current_user,'looma.leads','SELECT') OR has_any_column_privilege(current_user,'looma.leads','INSERT') OR has_table_privilege(current_user,'looma.members','SELECT') OR has_table_privilege(current_user,'looma.invitations','SELECT') THEN RAISE EXCEPTION 'Public table privileges'; END IF;
 BEGIN PERFORM 1 FROM looma.capture_receipts; RAISE EXCEPTION 'Receipt leak'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM looma.save_capture_form(NULL,'a2020000-0000-4000-8000-000000000001',current_setting('looma.test_config')::jsonb,0); RAISE EXCEPTION 'Public can configure forms'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 pub:=looma.public_capture_form(f); IF coalesce(pub->>'privacyNotice','') NOT LIKE '%public@example.test%' OR coalesce(pub->>'privacyNotice','') NOT LIKE '%Capture Test A%' THEN RAISE EXCEPTION 'Built-in notice missing'; END IF; IF pub IS NULL OR pub ? 'notify_email' OR pub ? 'business_id' OR pub ? 'notifyEmail' OR pub ? 'businessId' THEN RAISE EXCEPTION 'Bad public projection'; END IF;
 IF looma.public_capture_form(current_setting('looma.test_draft')::uuid) IS NOT NULL THEN RAISE EXCEPTION 'Draft exposed'; END IF;
 IF (looma.submit_capture(current_setting('looma.test_draft')::uuid,1,p,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'unavailable' THEN RAISE EXCEPTION 'Draft accepted'; END IF;
 IF (looma.submit_capture(f,999,p,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'unavailable' THEN RAISE EXCEPTION 'Stale form accepted'; END IF;
 IF (looma.submit_capture(f,1,p||'{"contactConsent":false}'::jsonb,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'invalid' THEN RAISE EXCEPTION 'Missing consent accepted'; END IF;
 IF (looma.submit_capture(f,1,p||'{"service":"Not offered"}'::jsonb,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'invalid' THEN RAISE EXCEPTION 'Unlisted service accepted'; END IF;
 res:=looma.submit_capture(f,1,p,repeat('a',64),repeat('b',64),repeat('c',64)); IF res->>'status' IS DISTINCT FROM 'created' OR res->>'ownerEmail' IS DISTINCT FROM 'owner-a@example.test' THEN RAISE EXCEPTION 'Capture failed or wrong recipient: %',res->>'status'; END IF;
 PERFORM set_config('looma.test_receipt',res->>'receiptId',true);
 IF (looma.submit_capture(f,1,p,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'duplicate' THEN RAISE EXCEPTION 'Duplicate created'; END IF;
 -- Eight more attempts on the same bucket; 11th must be rejected (first two already counted).
 FOR i IN 1..8 LOOP IF (looma.submit_capture(f,1,p,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'duplicate' THEN RAISE EXCEPTION 'Unexpected duplicate outcome'; END IF; END LOOP;
 IF (looma.submit_capture(f,1,p,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'limited' THEN RAISE EXCEPTION 'Rate limit failed'; END IF;
 PERFORM looma.capture_mail_result(current_setting('looma.test_receipt')::uuid,'owner','sent');
END $$;
RESET ROLE;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','capture-test-owner-b',true),set_config('looma.email','owner-b@example.test',true);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM looma.leads WHERE capture_form_id=current_setting('looma.test_form')::uuid) OR EXISTS(SELECT 1 FROM looma.capture_receipts WHERE form_id=current_setting('looma.test_form')::uuid) THEN RAISE EXCEPTION 'Captured lead or receipt leaks across tenants'; END IF; END $$;
SELECT set_config('looma.actor','capture-test-staff',true),set_config('looma.email','staff@example.test',true);
DO $$ DECLARE lid uuid; BEGIN
 SELECT id INTO lid FROM looma.leads WHERE capture_form_id=current_setting('looma.test_form')::uuid;
 IF lid IS NULL THEN RAISE EXCEPTION 'Staff cannot read captured lead'; END IF;
 IF EXISTS(SELECT 1 FROM looma.capture_receipts WHERE form_id=current_setting('looma.test_form')::uuid) THEN RAISE EXCEPTION 'Staff receipt leak'; END IF;
 BEGIN PERFORM looma.withdraw_capture_consent('a2020000-0000-4000-8000-000000000001',lid,'contact',1); RAISE EXCEPTION 'Staff withdrawal succeeded' USING ERRCODE='XX000'; EXCEPTION WHEN raise_exception THEN NULL; END;
END $$;
SELECT set_config('looma.actor','capture-test-owner-a',true),set_config('looma.email','owner-a@example.test',true);
DO $$ DECLARE lid uuid; BEGIN
 IF (SELECT count(*) FROM looma.leads WHERE capture_form_id=current_setting('looma.test_form')::uuid)<>1 THEN RAISE EXCEPTION 'Expected exactly one lead'; END IF;
 SELECT id INTO lid FROM looma.leads WHERE capture_form_id=current_setting('looma.test_form')::uuid AND business_id='a2020000-0000-4000-8000-000000000001' AND stage='New Lead' AND source='Website embed' AND contact_consent AND NOT marketing_consent;
 IF lid IS NULL THEN RAISE EXCEPTION 'Incorrect lead or consent'; END IF;
 IF NOT EXISTS(SELECT 1 FROM looma.capture_receipts WHERE lead_id=lid AND contact_consent AND NOT marketing_consent AND owner_mail='sent' AND privacy_notice LIKE '%public@example.test%') THEN RAISE EXCEPTION 'Missing consent receipt'; END IF;
 IF NOT EXISTS(SELECT 1 FROM looma.activity WHERE lead_id=lid AND event='Created' AND actor_id LIKE 'public-form:%') THEN RAISE EXCEPTION 'Missing audit'; END IF;
 BEGIN UPDATE looma.leads SET marketing_consent=true WHERE id=lid; RAISE EXCEPTION 'Consent tampering allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM looma.withdraw_capture_consent('a2020000-0000-4000-8000-000000000001',lid,'contact',1);
 IF NOT EXISTS(SELECT 1 FROM looma.leads WHERE id=lid AND contact_consent=false AND marketing_consent=false AND revision=2) OR NOT EXISTS(SELECT 1 FROM looma.capture_receipts WHERE lead_id=lid AND contact_consent) THEN RAISE EXCEPTION 'Withdrawal or immutable evidence failed'; END IF;
END $$;
SELECT looma.save_capture_form(current_setting('looma.test_form')::uuid,'a2020000-0000-4000-8000-000000000001',current_setting('looma.test_config')::jsonb||'{"published":false}'::jsonb,1);
RESET ROLE;
SET LOCAL ROLE looma_capture;
DO $$ BEGIN
 IF looma.public_capture_form(current_setting('looma.test_form')::uuid) IS NOT NULL THEN RAISE EXCEPTION 'Unpublished form exposed'; END IF;
 IF (looma.submit_capture(current_setting('looma.test_form')::uuid,1,current_setting('looma.test_payload')::jsonb,repeat('a',64),repeat('b',64),repeat('c',64))->>'status') IS DISTINCT FROM 'unavailable' THEN RAISE EXCEPTION 'Unpublished form accepted'; END IF;
END $$;
SELECT 'PASS: built-in privacy and capture security assertions; rolling back' AS result;
ROLLBACK;
