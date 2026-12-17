-- Development only, original migration owner. Rolls back all fixtures.
BEGIN;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','entitlement-test-owner',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('a8080000-0000-4000-8000-000000000001','entitlement-test-owner','Trial company');
DO $$ BEGIN
 IF (looma.account_status()->>'limit')::int<>1 OR (looma.account_status()->>'used')::int<>1 OR (looma.account_status()->>'plan')<>'trial' THEN RAISE EXCEPTION 'Trial status wrong'; END IF;
 BEGIN INSERT INTO looma.businesses(owner_id,name) VALUES('entitlement-test-owner','Second company'); RAISE EXCEPTION 'Second trial company allowed'; EXCEPTION WHEN SQLSTATE 'P0032' THEN NULL; END;
 BEGIN PERFORM looma.admin_entitlement('entitlement-test-owner','premium',NULL,false,'Unauthorized'); RAISE EXCEPTION 'Runtime can upgrade'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE looma.account_entitlements SET plan='premium'; RAISE EXCEPTION 'Runtime can write plan'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
INSERT INTO looma.leads(id,business_id,name,service) VALUES('a8080000-0000-4000-8000-000000000002','a8080000-0000-4000-8000-000000000001','Fixture lead','Roofing');
RESET ROLE;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM looma.account_entitlements WHERE owner_id='entitlement-test-owner' AND trial_ends_at-trial_started_at=interval '336 hours') THEN RAISE EXCEPTION 'Trial length wrong'; END IF; END $$;
-- Simulate time passing without changing the clock.
UPDATE looma.account_entitlements SET trial_started_at=now()-interval '15 days',trial_ends_at=now()-interval '1 day' WHERE owner_id='entitlement-test-owner';
SET LOCAL ROLE looma_runtime;
DO $$ BEGIN
 IF looma.company_access('a8080000-0000-4000-8000-000000000001') OR (looma.account_status()->>'active')::boolean THEN RAISE EXCEPTION 'Expired access allowed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM looma.leads WHERE id='a8080000-0000-4000-8000-000000000002') THEN RAISE EXCEPTION 'Read-only data lost'; END IF;
 BEGIN UPDATE looma.leads SET name='Blocked' WHERE id='a8080000-0000-4000-8000-000000000002'; RAISE EXCEPTION 'Expired edit allowed'; EXCEPTION WHEN SQLSTATE 'P0031' THEN NULL; END;
 BEGIN INSERT INTO looma.businesses(owner_id,name) VALUES('entitlement-test-owner','Reset'); RAISE EXCEPTION 'Trial reset allowed'; EXCEPTION WHEN SQLSTATE 'P0031' THEN NULL; END;
END $$;
RESET ROLE;
SELECT looma.admin_entitlement('entitlement-test-owner','starter',NULL,false,'Test upgrade');
SET LOCAL ROLE looma_runtime;
INSERT INTO looma.businesses(owner_id,name) VALUES('entitlement-test-owner','Second paid company');
DO $$ BEGIN
 BEGIN INSERT INTO looma.businesses(owner_id,name) VALUES('entitlement-test-owner','Third starter company'); RAISE EXCEPTION 'Starter limit bypass'; EXCEPTION WHEN SQLSTATE 'P0032' THEN NULL; END;
END $$;
SELECT set_config('looma.actor','entitlement-test-other',true);
DO $$ BEGIN IF looma.company_access('a8080000-0000-4000-8000-000000000001') OR (looma.account_status()->>'used')::int<>0 THEN RAISE EXCEPTION 'Cross-account access'; END IF; END $$;
RESET ROLE;
SELECT 'Entitlement checks passed' AS result;
ROLLBACK;
