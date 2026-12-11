-- Run as original migration owner, after 002_crm.sql, on development only.
BEGIN;
CREATE TABLE looma.invitations (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), business_id uuid NOT NULL REFERENCES looma.businesses(id) ON DELETE CASCADE,
 email text NOT NULL CHECK (email=lower(btrim(email)) AND length(email) BETWEEN 3 AND 254),
 role text NOT NULL CHECK(role IN ('staff','manager')), created_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL DEFAULT now()+interval '7 days', accepted_at timestamptz, accepted_by text, revoked_at timestamptz,
 UNIQUE(business_id,email), CHECK ((accepted_at IS NULL)=(accepted_by IS NULL))
);
ALTER TABLE looma.invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.invitations FORCE ROW LEVEL SECURITY;
CREATE FUNCTION looma.actor_email() RETURNS text LANGUAGE sql STABLE SET search_path=pg_catalog AS $$ SELECT nullif(lower(btrim(current_setting('looma.email',true))),'') $$;
REVOKE ALL ON FUNCTION looma.actor_email() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.actor_email() TO looma_runtime;
CREATE POLICY invite_owner ON looma.invitations FOR SELECT TO looma_runtime USING(looma.is_owner(business_id));
CREATE POLICY invite_recipient ON looma.invitations FOR SELECT TO looma_runtime USING(looma.actor() IS NOT NULL AND email=looma.actor_email() AND accepted_at IS NULL AND revoked_at IS NULL AND expires_at>now());
CREATE POLICY invite_definer ON looma.invitations FOR ALL TO CURRENT_USER USING(true) WITH CHECK(true);
CREATE POLICY member_lookup_definer ON looma.members FOR SELECT TO CURRENT_USER USING(true);
CREATE POLICY member_accept_definer ON looma.members FOR INSERT TO CURRENT_USER WITH CHECK(true);
GRANT SELECT ON looma.invitations TO looma_runtime;
-- Membership insertion must now go through verified-email acceptance.
REVOKE INSERT ON looma.members FROM looma_runtime;
CREATE TABLE looma.invite_send_log(business_id uuid NOT NULL REFERENCES looma.businesses(id) ON DELETE CASCADE, created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX invite_send_log_time ON looma.invite_send_log(business_id,created_at);
ALTER TABLE looma.invite_send_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.invite_send_log FORCE ROW LEVEL SECURITY;
CREATE POLICY invite_log_definer ON looma.invite_send_log FOR ALL TO CURRENT_USER USING(true) WITH CHECK(true);
CREATE FUNCTION looma.issue_invite(bid uuid, recipient text, access_role text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE result uuid; prior looma.invitations%ROWTYPE;
BEGIN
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
CREATE FUNCTION looma.revoke_invite(iid uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
BEGIN
 UPDATE looma.invitations SET revoked_at=now() WHERE id=iid AND looma.is_owner(business_id) AND accepted_at IS NULL AND revoked_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invitation unavailable'; END IF;
END $$;
CREATE FUNCTION looma.accept_invite(iid uuid) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE inv looma.invitations%ROWTYPE; actor_id text:=looma.actor();
BEGIN
 IF actor_id IS NULL OR looma.actor_email() IS NULL THEN RAISE EXCEPTION 'Invitation unavailable'; END IF;
 SELECT * INTO inv FROM looma.invitations WHERE id=iid AND email=looma.actor_email() AND accepted_at IS NULL AND revoked_at IS NULL AND expires_at>now() FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invitation unavailable'; END IF;
 IF NOT EXISTS(SELECT 1 FROM looma.businesses WHERE id=inv.business_id AND owner_id<>actor_id) THEN RAISE EXCEPTION 'Invitation unavailable'; END IF;
 INSERT INTO looma.members(business_id,user_id,role) VALUES(inv.business_id,actor_id,inv.role) ON CONFLICT DO NOTHING;
 UPDATE looma.invitations SET accepted_at=now(),accepted_by=actor_id WHERE id=iid;
 RETURN inv.business_id;
END $$;
-- Recipient can see the name only of a business that invited their verified email.
CREATE FUNCTION looma.invited_business_name(bid uuid) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
 SELECT name FROM looma.businesses WHERE id=bid AND EXISTS(SELECT 1 FROM looma.invitations i WHERE i.business_id=bid AND i.email=looma.actor_email() AND looma.actor() IS NOT NULL AND i.accepted_at IS NULL AND i.revoked_at IS NULL AND i.expires_at>now())
$$;
REVOKE ALL ON FUNCTION looma.issue_invite(uuid,text,text),looma.revoke_invite(uuid),looma.accept_invite(uuid),looma.invited_business_name(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.issue_invite(uuid,text,text),looma.revoke_invite(uuid),looma.accept_invite(uuid),looma.invited_business_name(uuid) TO looma_runtime;
COMMIT;
