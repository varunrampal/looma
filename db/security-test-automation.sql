-- Development only, as migration owner. No external emails sent. All changes rolled back.
BEGIN;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','booking-owner',true),set_config('looma.email','owner@example.test',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('a7070000-0000-4000-8000-000000000001','booking-owner','Booking test');
INSERT INTO looma.members(business_id,user_id,role) VALUES('a7070000-0000-4000-8000-000000000001','booking-staff','staff');
SELECT looma.save_booking_settings('a7070000-0000-4000-8000-000000000001','{"weekdays":[1,2,3,4,5,6,7],"opens":"08:00","closes":"17:00","enforceHours":false,"enabled":true,"untouched":true,"dueFollowup":true,"reminder":true,"afterVisit":true,"quoteFollowup":true,"templates":{}}');
INSERT INTO looma.leads(id,business_id,name,service,email,follow_up) VALUES('a7070000-0000-4000-8000-000000000002','a7070000-0000-4000-8000-000000000001','Test lead','Roofing','customer@example.test',current_date-1),('a7070000-0000-4000-8000-000000000003','a7070000-0000-4000-8000-000000000001','Second lead','Roofing','other@example.test',NULL);
SELECT set_config('looma.test_appt',looma.save_appointment('a7070000-0000-4000-8000-000000000001','a7070000-0000-4000-8000-000000000002',NULL,0,'booking-staff','Visit','',now()+interval '2 hours',now()+interval '3 hours','book')::text,true);
DO $$ DECLARE denied boolean:=false; BEGIN
 IF NOT EXISTS(SELECT 1 FROM looma.leads WHERE id='a7070000-0000-4000-8000-000000000002' AND stage='Appointment Booked') THEN RAISE EXCEPTION 'Pipeline not synced'; END IF;
 BEGIN PERFORM looma.save_appointment('a7070000-0000-4000-8000-000000000001','a7070000-0000-4000-8000-000000000003',NULL,0,'booking-staff','Overlap','',now()+interval '2 hours 30 minutes',now()+interval '4 hours','book'); EXCEPTION WHEN exclusion_violation THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Overlapping staff booking allowed'; END IF;
 denied:=false; BEGIN PERFORM looma.save_appointment('a7070000-0000-4000-8000-000000000001','a7070000-0000-4000-8000-000000000002',NULL,0,'booking-owner','Duplicate','',now()+interval '4 hours',now()+interval '5 hours','book'); EXCEPTION WHEN unique_violation THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Second active appointment allowed'; END IF;
 denied:=false; BEGIN PERFORM looma.claim_automation(); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END; IF NOT denied THEN RAISE EXCEPTION 'Runtime may claim worker jobs'; END IF;
END $$;
SELECT set_config('looma.actor','booking-staff',true);
DO $$ DECLARE denied boolean:=false; BEGIN
 IF NOT EXISTS(SELECT 1 FROM looma.appointments WHERE id=current_setting('looma.test_appt')::uuid) THEN RAISE EXCEPTION 'Staff cannot read appointment'; END IF;
 BEGIN PERFORM looma.save_booking_settings('a7070000-0000-4000-8000-000000000001','{}'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END; IF NOT denied THEN RAISE EXCEPTION 'Staff can change settings'; END IF;
END $$;
SELECT set_config('looma.actor','booking-other',true);
DO $$ DECLARE denied boolean:=false; BEGIN
 IF EXISTS(SELECT 1 FROM looma.appointments WHERE id=current_setting('looma.test_appt')::uuid) OR EXISTS(SELECT 1 FROM looma.automation_jobs WHERE business_id='a7070000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Cross-business read'; END IF;
 BEGIN PERFORM looma.save_appointment('a7070000-0000-4000-8000-000000000001','a7070000-0000-4000-8000-000000000002',current_setting('looma.test_appt')::uuid,1,'','','',NULL,NULL,'cancel'); EXCEPTION WHEN insufficient_privilege THEN denied:=true; END; IF NOT denied THEN RAISE EXCEPTION 'Cross-business mutation'; END IF;
END $$;
RESET ROLE;
-- Test the actual worker API without claiming unrelated real jobs: make test jobs due first, isolate existing jobs transactionally.
UPDATE looma.automation_jobs SET next_attempt=now()+interval '10 days' WHERE business_id<>'a7070000-0000-4000-8000-000000000001' AND state IN ('scheduled','leased');
UPDATE looma.automation_jobs SET next_attempt=now()-interval '2 days' WHERE business_id='a7070000-0000-4000-8000-000000000001' AND kind='reminder';
SET LOCAL ROLE looma_worker;
DO $$ DECLARE c record; p jsonb; denied boolean:=false; BEGIN
 BEGIN PERFORM count(*) FROM looma.leads; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END; IF NOT denied THEN RAISE EXCEPTION 'Worker has CRM table access'; END IF;
 SELECT * INTO c FROM looma.claim_automation(); IF c.id IS NULL THEN RAISE EXCEPTION 'Missing queued reminder'; END IF;
 p:=looma.prepare_automation(c.id,c.token,'Looma <team@example.test>'); IF p IS NOT NULL THEN RAISE EXCEPTION 'Customer message without consent'; END IF;
 SELECT * INTO c FROM looma.claim_automation(); IF c.id IS NULL THEN RAISE EXCEPTION 'Missing internal follow-up'; END IF;
 p:=looma.prepare_automation(c.id,c.token,'Looma <team@example.test>'); IF p->>'to' IS DISTINCT FROM 'owner@example.test' THEN RAISE EXCEPTION 'Internal reminder destination incorrect'; END IF;
 IF looma.prepare_automation(c.id,c.token,'Looma <team@example.test>') IS NOT NULL THEN RAISE EXCEPTION 'Lease prepared twice'; END IF;
 PERFORM looma.finish_automation(c.id,c.token,'retry','');
END $$;
RESET ROLE;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','booking-owner',true);
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM looma.automation_jobs WHERE business_id='a7070000-0000-4000-8000-000000000001' AND kind='due_followup' AND state='scheduled' AND attempts=1) THEN RAISE EXCEPTION 'Retry not persisted'; END IF; END $$;
SELECT looma.save_appointment('a7070000-0000-4000-8000-000000000001','a7070000-0000-4000-8000-000000000002',current_setting('looma.test_appt')::uuid,1,'','','',NULL,NULL,'cancel');
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM looma.leads WHERE id='a7070000-0000-4000-8000-000000000002' AND stage='Qualified') THEN RAISE EXCEPTION 'Cancel did not synchronize'; END IF; END $$;
RESET ROLE;
SET LOCAL ROLE looma_capture;
DO $$ DECLARE denied boolean:=false; BEGIN BEGIN PERFORM count(*) FROM looma.appointments; EXCEPTION WHEN insufficient_privilege THEN denied:=true; END; IF NOT denied THEN RAISE EXCEPTION 'Public role can read appointments'; END IF; END $$;
RESET ROLE;
ROLLBACK;
SELECT 'Automation security checks passed (rolled back)' AS result;
