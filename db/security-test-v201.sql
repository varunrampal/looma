-- Development ONLY. Run after 003_invitations.sql as migration owner able to SET ROLE looma_runtime.
-- Every fixture is rolled back. On any error click ROLLBACK; do not change role privileges to bypass tests.
BEGIN;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','crm-test-owner-a',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('a2010000-0000-4000-8000-000000000001','crm-test-owner-a','CRM Test A');
INSERT INTO looma.leads(id,business_id,name,service) VALUES('a2010000-0000-4000-8000-000000000002','a2010000-0000-4000-8000-000000000001','Test lead A','Roofing');
SELECT set_config('looma.email','owner@example.test',true);
SELECT set_config('looma.test_invite',looma.issue_invite('a2010000-0000-4000-8000-000000000001','staff@example.test','staff')::text,true);
SELECT set_config('looma.actor','crm-test-staff',true),set_config('looma.email','staff@example.test',true);
SELECT looma.accept_invite(current_setting('looma.test_invite')::uuid);
SELECT set_config('looma.actor','crm-test-owner-a',true),set_config('looma.email','owner@example.test',true);
DO $$ BEGIN
 IF (SELECT count(*) FROM looma.activity WHERE lead_id='a2010000-0000-4000-8000-000000000002' AND event='Created')<>1 THEN RAISE EXCEPTION 'Missing creation audit'; END IF;
END $$;
SELECT set_config('looma.actor','crm-test-owner-b',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('b2010000-0000-4000-8000-000000000001','crm-test-owner-b','CRM Test B');
INSERT INTO looma.leads(id,business_id,name,service) VALUES('b2010000-0000-4000-8000-000000000002','b2010000-0000-4000-8000-000000000001','Test lead B','HVAC');
DO $$ DECLARE n int; BEGIN
 IF EXISTS(SELECT 1 FROM looma.businesses WHERE id='a2010000-0000-4000-8000-000000000001') OR EXISTS(SELECT 1 FROM looma.leads WHERE id='a2010000-0000-4000-8000-000000000002') OR EXISTS(SELECT 1 FROM looma.activity WHERE lead_id='a2010000-0000-4000-8000-000000000002') THEN RAISE EXCEPTION 'Cross-tenant read'; END IF;
 UPDATE looma.leads SET name='BAD' WHERE id='a2010000-0000-4000-8000-000000000002'; GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'Cross-tenant update'; END IF;
 BEGIN INSERT INTO looma.leads(business_id,name,service) VALUES('a2010000-0000-4000-8000-000000000001','BAD','BAD'); RAISE EXCEPTION 'Cross-tenant insert'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO looma.members(business_id,user_id,role) VALUES('a2010000-0000-4000-8000-000000000001','crm-test-owner-b','manager'); RAISE EXCEPTION 'Self-grant succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('looma.actor','crm-test-staff',true);
DO $$ DECLARE n int; BEGIN
 IF NOT EXISTS(SELECT 1 FROM looma.leads WHERE id='a2010000-0000-4000-8000-000000000002') OR EXISTS(SELECT 1 FROM looma.leads WHERE id='b2010000-0000-4000-8000-000000000002') THEN RAISE EXCEPTION 'Incorrect staff visibility'; END IF;
 INSERT INTO looma.leads(business_id,name,service) VALUES('a2010000-0000-4000-8000-000000000001','Staff lead','Test');
 UPDATE looma.leads SET stage='Contacted' WHERE id='a2010000-0000-4000-8000-000000000002' AND revision=1; GET DIAGNOSTICS n=ROW_COUNT; IF n<>1 THEN RAISE EXCEPTION 'Staff edit failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM looma.leads WHERE id='a2010000-0000-4000-8000-000000000002' AND revision=2) THEN RAISE EXCEPTION 'Revision did not advance'; END IF;
 UPDATE looma.leads SET stage='Won' WHERE id='a2010000-0000-4000-8000-000000000002' AND revision=1; GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'Stale update accepted'; END IF;
 IF NOT EXISTS(SELECT 1 FROM looma.activity WHERE lead_id='a2010000-0000-4000-8000-000000000002' AND event='Stage changed' AND actor_id='crm-test-staff') THEN RAISE EXCEPTION 'Missing staff audit'; END IF;
 BEGIN UPDATE looma.leads SET archived_at=now() WHERE id='a2010000-0000-4000-8000-000000000002'; RAISE EXCEPTION 'Staff archive succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE looma.leads SET business_id='b2010000-0000-4000-8000-000000000001' WHERE id='a2010000-0000-4000-8000-000000000002'; RAISE EXCEPTION 'Lead reassignment succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO looma.members(business_id,user_id,role) VALUES('a2010000-0000-4000-8000-000000000001','attacker','manager'); RAISE EXCEPTION 'Staff grant succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE looma.members SET role='manager' WHERE user_id='crm-test-staff'; GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'Staff escalation'; END IF;
 BEGIN DELETE FROM looma.activity WHERE lead_id='a2010000-0000-4000-8000-000000000002'; RAISE EXCEPTION 'Audit deletion allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO looma.activity(business_id,lead_id,actor_id,event) VALUES('a2010000-0000-4000-8000-000000000001','a2010000-0000-4000-8000-000000000002','fake','fake'); RAISE EXCEPTION 'Audit forgery allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('looma.actor','crm-test-owner-a',true);
DO $$ DECLARE n int; BEGIN
 UPDATE looma.leads SET archived_at=now() WHERE id='a2010000-0000-4000-8000-000000000002'; GET DIAGNOSTICS n=ROW_COUNT; IF n<>1 THEN RAISE EXCEPTION 'Owner archive failed'; END IF;
 UPDATE looma.leads SET archived_at=NULL WHERE id='a2010000-0000-4000-8000-000000000002'; GET DIAGNOSTICS n=ROW_COUNT; IF n<>1 THEN RAISE EXCEPTION 'Owner restore failed'; END IF;
 DELETE FROM looma.members WHERE business_id='a2010000-0000-4000-8000-000000000001' AND user_id='crm-test-staff'; GET DIAGNOSTICS n=ROW_COUNT; IF n<>1 THEN RAISE EXCEPTION 'Owner revoke failed'; END IF;
END $$;
SELECT set_config('looma.actor','crm-test-staff',true);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM looma.businesses) OR EXISTS(SELECT 1 FROM looma.leads) OR EXISTS(SELECT 1 FROM looma.activity) THEN RAISE EXCEPTION 'Revoked staff still has access'; END IF; END $$;
SELECT set_config('looma.actor','',true);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM looma.businesses) OR EXISTS(SELECT 1 FROM looma.leads) OR EXISTS(SELECT 1 FROM looma.members) OR EXISTS(SELECT 1 FROM looma.activity) THEN RAISE EXCEPTION 'Anonymous data leak'; END IF; END $$;
SELECT 'PASS: CRM database security assertions completed; rolling back fixtures' AS result;
ROLLBACK;
