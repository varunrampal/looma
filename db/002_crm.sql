-- Run once as the same migration owner on development, AFTER 001.sql. Atomic, additive.
BEGIN;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='looma' AND c.relname='businesses' AND c.relowner=(SELECT oid FROM pg_roles WHERE rolname=current_user)) THEN RAISE EXCEPTION 'Run as the original migration owner'; END IF;
 IF current_user='looma_runtime' THEN RAISE EXCEPTION 'Do not run migrations as runtime'; END IF;
END $$;
ALTER TABLE looma.leads ADD COLUMN email text NOT NULL DEFAULT '' CHECK(length(email)<=254),
 ADD COLUMN phone text NOT NULL DEFAULT '' CHECK(length(phone)<=50),
 ADD COLUMN address text NOT NULL DEFAULT '' CHECK(length(address)<=500),
 ADD COLUMN priority text NOT NULL DEFAULT 'Medium' CHECK(priority IN ('Low','Medium','High','Urgent')),
 ADD COLUMN quote_cents bigint CHECK(quote_cents BETWEEN 0 AND 99999999999),
 ADD COLUMN currency text NOT NULL DEFAULT 'CAD' CHECK(currency IN ('CAD','USD')),
 ADD COLUMN follow_up date,
 ADD COLUMN notes text NOT NULL DEFAULT '' CHECK(length(notes)<=10000),
 ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now(),
 ADD COLUMN revision integer NOT NULL DEFAULT 1 CHECK(revision>0),
 ADD COLUMN archived_at timestamptz;
CREATE INDEX leads_crm_page ON looma.leads(business_id,created_at DESC,id DESC);
CREATE INDEX leads_crm_stage ON looma.leads(business_id,stage) WHERE archived_at IS NULL;
CREATE INDEX leads_crm_follow_up ON looma.leads(business_id,follow_up) WHERE archived_at IS NULL;
-- The definer is the migration owner. Explicit owner-only read policy avoids recursive member/business policies under FORCE RLS.
CREATE POLICY migration_owner_lookup ON looma.businesses FOR SELECT TO CURRENT_USER USING (true);
CREATE FUNCTION looma.is_owner(bid uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
 SELECT EXISTS(SELECT 1 FROM looma.businesses b WHERE b.id=bid AND b.owner_id=looma.actor())
$$;
REVOKE ALL ON FUNCTION looma.is_owner(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.is_owner(uuid) TO looma_runtime;
CREATE POLICY member_owner_read ON looma.members FOR SELECT TO looma_runtime USING(looma.is_owner(business_id));
CREATE POLICY member_owner_insert ON looma.members FOR INSERT TO looma_runtime WITH CHECK(looma.is_owner(business_id) AND user_id<>looma.actor());
CREATE POLICY member_owner_update ON looma.members FOR UPDATE TO looma_runtime USING(looma.is_owner(business_id)) WITH CHECK(looma.is_owner(business_id) AND user_id<>looma.actor());
CREATE POLICY member_owner_delete ON looma.members FOR DELETE TO looma_runtime USING(looma.is_owner(business_id));
GRANT INSERT, DELETE ON looma.members TO looma_runtime;
GRANT UPDATE(role) ON looma.members TO looma_runtime;
DROP POLICY lead_create ON looma.leads;
CREATE POLICY lead_create ON looma.leads FOR INSERT TO looma_runtime WITH CHECK(archived_at IS NULL AND EXISTS(SELECT 1 FROM looma.businesses b WHERE b.id=leads.business_id));
CREATE POLICY lead_edit ON looma.leads FOR UPDATE TO looma_runtime USING(looma.is_owner(business_id) OR (archived_at IS NULL AND EXISTS(SELECT 1 FROM looma.members m WHERE m.business_id=leads.business_id AND m.user_id=looma.actor()))) WITH CHECK(looma.is_owner(business_id) OR (archived_at IS NULL AND EXISTS(SELECT 1 FROM looma.members m WHERE m.business_id=leads.business_id AND m.user_id=looma.actor())));
GRANT UPDATE(name,service,email,phone,address,priority,quote_cents,currency,follow_up,notes,stage,archived_at) ON looma.leads TO looma_runtime;
-- Restrict old broad INSERT so callers cannot supply revision or archived state.
REVOKE INSERT ON looma.leads FROM looma_runtime;
GRANT INSERT(id,business_id,name,service,email,phone,address,priority,quote_cents,currency,follow_up,notes,stage) ON looma.leads TO looma_runtime;
CREATE TABLE looma.activity(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),business_id uuid NOT NULL REFERENCES looma.businesses(id),lead_id uuid NOT NULL REFERENCES looma.leads(id),actor_id text NOT NULL,event text NOT NULL,changes jsonb NOT NULL DEFAULT '{}'::jsonb,created_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX activity_lead_time ON looma.activity(business_id,lead_id,created_at DESC,id DESC);
ALTER TABLE looma.activity ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.activity FORCE ROW LEVEL SECURITY;
CREATE POLICY activity_read ON looma.activity FOR SELECT TO looma_runtime USING(EXISTS(SELECT 1 FROM looma.businesses b WHERE b.id=activity.business_id));
CREATE POLICY activity_writer ON looma.activity FOR INSERT TO CURRENT_USER WITH CHECK(true);
GRANT SELECT ON looma.activity TO looma_runtime;
CREATE FUNCTION looma.lead_revision() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,looma AS $$ BEGIN NEW.revision:=OLD.revision+1; NEW.updated_at:=now(); RETURN NEW; END $$;
CREATE TRIGGER lead_revision BEFORE UPDATE ON looma.leads FOR EACH ROW EXECUTE FUNCTION looma.lead_revision();
CREATE FUNCTION looma.record_lead_event() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
DECLARE event_name text; changed jsonb; actor_id text;
BEGIN
 actor_id:=looma.actor(); IF actor_id IS NULL THEN RAISE EXCEPTION 'Actor required'; END IF;
 IF TG_OP='INSERT' THEN event_name:='Created'; changed:='{}';
 ELSE
  event_name:=CASE WHEN OLD.archived_at IS NULL AND NEW.archived_at IS NOT NULL THEN 'Archived' WHEN OLD.archived_at IS NOT NULL AND NEW.archived_at IS NULL THEN 'Restored' WHEN OLD.stage<>NEW.stage THEN 'Stage changed' ELSE 'Updated' END;
  -- Record changed field names, not sensitive historical contact data or notes.
  SELECT coalesce(jsonb_object_agg(n.key, true),'{}'::jsonb) INTO changed FROM jsonb_each(to_jsonb(NEW)) n WHERE n.key NOT IN ('updated_at','revision') AND n.value IS DISTINCT FROM (to_jsonb(OLD)->n.key);
  IF OLD.stage<>NEW.stage THEN changed:=changed||jsonb_build_object('from_stage',OLD.stage,'to_stage',NEW.stage); END IF;
 END IF;
 INSERT INTO looma.activity(business_id,lead_id,actor_id,event,changes) VALUES(NEW.business_id,NEW.id,actor_id,event_name,changed);
 RETURN NEW;
END $$;
CREATE TRIGGER lead_activity AFTER INSERT OR UPDATE ON looma.leads FOR EACH ROW EXECUTE FUNCTION looma.record_lead_event();
REVOKE ALL ON FUNCTION looma.record_lead_event(),looma.lead_revision() FROM PUBLIC;
COMMIT;
