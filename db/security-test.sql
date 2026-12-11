-- Run as database owner on a disposable development branch after 001.sql.
-- All test data rolls back. Requires permission to SET ROLE looma_runtime.
BEGIN;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','test-a',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','test-a','Test A');
INSERT INTO looma.leads(business_id,name,service) VALUES('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','A lead','Roofing');
SELECT set_config('looma.actor','test-b',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb','test-b','Test B');
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM looma.businesses WHERE id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa') THEN RAISE EXCEPTION 'Tenant leak'; END IF;
 IF EXISTS(SELECT 1 FROM looma.leads WHERE business_id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa') THEN RAISE EXCEPTION 'Lead leak'; END IF;
 BEGIN INSERT INTO looma.leads(business_id,name,service) VALUES('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','bad','bad'); RAISE EXCEPTION 'Cross tenant insert succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO looma.businesses(owner_id,name) VALUES('test-a','bad'); RAISE EXCEPTION 'Identity spoof succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('looma.actor','',true);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM looma.businesses) OR EXISTS(SELECT 1 FROM looma.leads) THEN RAISE EXCEPTION 'Anonymous leak'; END IF; END $$;
ROLLBACK;
