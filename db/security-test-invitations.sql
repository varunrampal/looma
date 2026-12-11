-- Development only, after 003. All fixtures rolled back.
BEGIN;
SET LOCAL ROLE looma_runtime;
SELECT set_config('looma.actor','invite-test-owner',true),set_config('looma.email','owner@example.test',true);
INSERT INTO looma.businesses(id,owner_id,name) VALUES('a3010000-0000-4000-8000-000000000001','invite-test-owner','Invitation Test');
SELECT set_config('looma.test_invite',looma.issue_invite('a3010000-0000-4000-8000-000000000001','staff@example.test','staff')::text,true);
SELECT set_config('looma.test_revoke',looma.issue_invite('a3010000-0000-4000-8000-000000000001','revoked@example.test','staff')::text,true);
SELECT looma.revoke_invite(current_setting('looma.test_revoke')::uuid);
SELECT set_config('looma.actor','invite-test-other',true),set_config('looma.email','other@example.test',true);
DO $$ DECLARE denied boolean:=false; BEGIN
 IF EXISTS(SELECT 1 FROM looma.invitations WHERE id=current_setting('looma.test_invite')::uuid) THEN RAISE EXCEPTION 'Invite leak'; END IF;
 BEGIN PERFORM looma.accept_invite(current_setting('looma.test_invite')::uuid); EXCEPTION WHEN raise_exception THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Wrong email accepted'; END IF;
 denied:=false;
 BEGIN PERFORM looma.issue_invite('a3010000-0000-4000-8000-000000000001','attacker@example.test','manager'); EXCEPTION WHEN raise_exception THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Non-owner invited'; END IF;
END $$;
SELECT set_config('looma.actor','invite-test-revoked',true),set_config('looma.email','revoked@example.test',true);
DO $$ DECLARE denied boolean:=false; BEGIN
 BEGIN PERFORM looma.accept_invite(current_setting('looma.test_revoke')::uuid); EXCEPTION WHEN raise_exception THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Revoked invite accepted'; END IF;
END $$;
SELECT set_config('looma.actor','invite-test-staff',true),set_config('looma.email','staff@example.test',true);
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM looma.invitations WHERE id=current_setting('looma.test_invite')::uuid) THEN RAISE EXCEPTION 'Recipient cannot see invite'; END IF;
 IF EXISTS(SELECT 1 FROM looma.businesses WHERE id='a3010000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Access before acceptance'; END IF;
END $$;
SELECT looma.accept_invite(current_setting('looma.test_invite')::uuid);
DO $$ DECLARE denied boolean:=false; BEGIN
 IF NOT EXISTS(SELECT 1 FROM looma.members WHERE business_id='a3010000-0000-4000-8000-000000000001' AND user_id='invite-test-staff' AND role='staff') THEN RAISE EXCEPTION 'Membership missing'; END IF;
 BEGIN PERFORM looma.accept_invite(current_setting('looma.test_invite')::uuid); EXCEPTION WHEN raise_exception THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Invite replay accepted'; END IF;
END $$;
SELECT set_config('looma.actor','invite-test-owner',true),set_config('looma.email','owner@example.test',true);
DELETE FROM looma.members WHERE business_id='a3010000-0000-4000-8000-000000000001' AND user_id='invite-test-staff';
SELECT set_config('looma.actor','invite-test-staff',true),set_config('looma.email','staff@example.test',true);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM looma.businesses WHERE id='a3010000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Removed member retains access'; END IF; END $$;
SELECT 'PASS: invitation security checks; rolling back' AS result;
ROLLBACK;
