-- Development only, run as migration owner after 006. All test records rolled back.
BEGIN;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','experience-owner',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('a6060000-0000-4000-8000-000000000001','experience-owner','Experience test');
UPDATE looma.businesses SET timezone='America/Vancouver' WHERE id='a6060000-0000-4000-8000-000000000001';
INSERT INTO looma.members(business_id,user_id,role) VALUES('a6060000-0000-4000-8000-000000000001','experience-staff','staff');
INSERT INTO looma.leads(id,business_id,name,service) VALUES('a6060000-0000-4000-8000-000000000002','a6060000-0000-4000-8000-000000000001','Manual test','Roofing');
DO $$ DECLARE denied boolean:=false; BEGIN
 BEGIN INSERT INTO looma.lead_reviews(lead_id,reviewer_id) VALUES('a6060000-0000-4000-8000-000000000002','experience-owner'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Manual lead incorrectly reviewed'; END IF;
END $$;
-- Use the actual capture entrypoint to create a public lead.
SELECT set_config('looma.email','owner@example.test',true);
SELECT set_config('looma.test_form',looma.save_capture_form(NULL,'a6060000-0000-4000-8000-000000000001', '{"title":"Test quote","description":"Test","color":"#166b57","services":["Roofing"],"askPhone":false,"askPostal":false,"askTiming":false,"askDetails":false,"marketingOptIn":false,"privacyUrl":"https://example.test/privacy","published":true,"notifyOwner":false,"acknowledge":false}'::jsonb,0)::text,true);
RESET ROLE;
SET LOCAL ROLE looma_capture;
SELECT looma.submit_capture(current_setting('looma.test_form')::uuid,1,'{"name":"Public test","email":"experience@example.test","service":"Roofing","contactConsent":true,"marketingConsent":false,"source":"Hosted form"}'::jsonb,repeat('a',64),repeat('b',64),repeat('c',64));
RESET ROLE;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','experience-owner',true);
SELECT set_config('looma.test_lead',(SELECT id::text FROM looma.leads WHERE capture_form_id=current_setting('looma.test_form')::uuid),true);
DO $$ BEGIN IF current_setting('looma.test_lead',true) IS NULL OR current_setting('looma.test_lead',true)='' THEN RAISE EXCEPTION 'Capture fixture missing'; END IF; END $$;
SELECT set_config('looma.actor','experience-other',true);
DO $$ DECLARE denied boolean:=false; BEGIN
 BEGIN INSERT INTO looma.lead_reviews(lead_id,reviewer_id) VALUES(current_setting('looma.test_lead')::uuid,'experience-other'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Cross-tenant review accepted'; END IF;
END $$;
SELECT set_config('looma.actor','experience-staff',true);
DO $$ DECLARE n int; denied boolean:=false; BEGIN
 UPDATE looma.businesses SET timezone='America/Toronto' WHERE id='a6060000-0000-4000-8000-000000000001'; GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'Staff changed timezone'; END IF;
 BEGIN INSERT INTO looma.lead_reviews(lead_id,reviewer_id) VALUES(current_setting('looma.test_lead')::uuid,'experience-owner'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Reviewer spoof accepted'; END IF;
END $$;
INSERT INTO looma.lead_reviews(lead_id,reviewer_id) VALUES(current_setting('looma.test_lead')::uuid,'experience-staff') ON CONFLICT(lead_id) DO NOTHING;
INSERT INTO looma.lead_reviews(lead_id,reviewer_id) VALUES(current_setting('looma.test_lead')::uuid,'experience-staff') ON CONFLICT(lead_id) DO NOTHING;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM looma.leads WHERE id=current_setting('looma.test_lead')::uuid AND stage='New Lead' AND revision=1) THEN RAISE EXCEPTION 'Review changed lead stage or revision'; END IF; END $$;
SELECT set_config('looma.actor','experience-owner',true);
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM looma.lead_reviews WHERE lead_id=current_setting('looma.test_lead')::uuid) THEN RAISE EXCEPTION 'Shared review missing'; END IF; END $$;
SELECT set_config('looma.actor','experience-other',true);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM looma.lead_reviews WHERE lead_id=current_setting('looma.test_lead')::uuid) THEN RAISE EXCEPTION 'Review leaked'; END IF; END $$;
RESET ROLE;
SET LOCAL ROLE looma_capture;
DO $$ DECLARE denied boolean:=false; BEGIN BEGIN PERFORM lead_id FROM looma.lead_reviews; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END; IF NOT denied THEN RAISE EXCEPTION 'Public role can read reviews'; END IF; END $$;
SELECT 'PASS: CRM experience security checks; rolling back' AS result;
ROLLBACK;
