-- Company-wide public form branding. Additive: existing form colors stay explicit overrides.
BEGIN;
CREATE TABLE looma.business_branding(
 business_id uuid PRIMARY KEY REFERENCES looma.businesses(id) ON DELETE CASCADE,
 display_name text NOT NULL DEFAULT '' CHECK(length(display_name)<=120),
 logo_data text NOT NULL DEFAULT '' CHECK(length(logo_data)<=700000),
 brand_color text NOT NULL DEFAULT '#166b57' CHECK(brand_color ~ '^#[0-9a-fA-F]{6}$'),
 theme text NOT NULL DEFAULT 'clean' CHECK(theme IN ('clean','soft','bold')),
 updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE looma.business_branding ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.business_branding FORCE ROW LEVEL SECURITY;
CREATE POLICY branding_owner_read ON looma.business_branding FOR SELECT TO looma_runtime USING(looma.is_owner(business_id));
GRANT SELECT ON looma.business_branding TO looma_runtime;
ALTER TABLE looma.capture_forms ADD COLUMN color_override boolean NOT NULL DEFAULT true;
ALTER TABLE looma.capture_forms ALTER COLUMN color_override SET DEFAULT false;
CREATE FUNCTION looma.save_business_branding(bid uuid,cfg jsonb) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
BEGIN
 IF NOT looma.is_owner(bid) THEN RAISE EXCEPTION 'Owner permission required'; END IF;
 IF length(coalesce(cfg->>'displayName',''))>120 OR length(coalesce(cfg->>'logoData',''))>700000 OR coalesce(cfg->>'brandColor','') !~ '^#[0-9a-fA-F]{6}$' OR coalesce(cfg->>'theme','') NOT IN ('clean','soft','bold') THEN RAISE EXCEPTION 'Invalid branding'; END IF;
 IF coalesce(cfg->>'logoData','')<>'' AND cfg->>'logoData' !~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/]+=*$' THEN RAISE EXCEPTION 'Invalid logo'; END IF;
 INSERT INTO looma.business_branding(business_id,display_name,logo_data,brand_color,theme,updated_at)
 VALUES(bid,coalesce(cfg->>'displayName',''),coalesce(cfg->>'logoData',''),cfg->>'brandColor',cfg->>'theme',now())
 ON CONFLICT(business_id) DO UPDATE SET display_name=excluded.display_name,logo_data=excluded.logo_data,brand_color=excluded.brand_color,theme=excluded.theme,updated_at=now();
END $$;
CREATE FUNCTION looma.set_capture_color_override(fid uuid,bid uuid,enabled boolean) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
BEGIN
 IF NOT looma.is_owner(bid) THEN RAISE EXCEPTION 'Owner permission required'; END IF;
 UPDATE looma.capture_forms SET color_override=enabled WHERE id=fid AND business_id=bid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Form unavailable'; END IF;
END $$;
CREATE OR REPLACE FUNCTION looma.public_capture_form(fid uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,looma AS $$
 SELECT jsonb_build_object('id',f.id,'businessName',coalesce(nullif(bb.display_name,''),b.name),'logo',coalesce(bb.logo_data,''),'theme',coalesce(bb.theme,'clean'),'title',f.title,'description',f.description,'color',CASE WHEN f.color_override THEN f.color ELSE coalesce(bb.brand_color,'#166b57') END,'services',f.services,'askPhone',f.ask_phone,'askPostal',f.ask_postal,'askTiming',f.ask_timing,'askDetails',f.ask_details,'marketingOptIn',f.marketing_opt_in,'privacyUrl',f.privacy_url,'privacyNotice',CASE WHEN f.privacy_url='' THEN looma.builtin_privacy_notice(b.name,f.privacy_contact,f.marketing_opt_in) END,'revision',f.revision)
 FROM looma.capture_forms f JOIN looma.businesses b ON b.id=f.business_id LEFT JOIN looma.business_branding bb ON bb.business_id=b.id WHERE f.id=fid AND f.published AND looma.company_active(f.business_id)
$$;
REVOKE ALL ON FUNCTION looma.save_business_branding(uuid,jsonb),looma.set_capture_color_override(uuid,uuid,boolean),looma.public_capture_form(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION looma.save_business_branding(uuid,jsonb),looma.set_capture_color_override(uuid,uuid,boolean) TO looma_runtime;
GRANT EXECUTE ON FUNCTION looma.public_capture_form(uuid) TO looma_capture;
COMMIT;
