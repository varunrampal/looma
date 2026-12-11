-- Apply once after 005 on development, using the original migration owner.
BEGIN;
ALTER TABLE looma.businesses ADD COLUMN timezone text NOT NULL DEFAULT 'UTC' CHECK(timezone IN ('UTC','America/Vancouver','America/Edmonton','America/Regina','America/Winnipeg','America/Toronto','America/Halifax','America/St_Johns','America/Los_Angeles','America/Phoenix','America/Denver','America/Chicago','America/New_York','America/Anchorage','Pacific/Honolulu'));
-- Restrict updates to timezone only, and only for the business owner.
CREATE POLICY business_timezone_owner ON looma.businesses FOR UPDATE TO looma_runtime USING(owner_id=looma.actor()) WITH CHECK(owner_id=looma.actor());
GRANT UPDATE(timezone) ON looma.businesses TO looma_runtime;
-- Shared team acknowledgement, not a sales stage or lead edit. No historical lead changes.
CREATE TABLE looma.lead_reviews(lead_id uuid PRIMARY KEY REFERENCES looma.leads(id) ON DELETE CASCADE, reviewed_at timestamptz NOT NULL DEFAULT now(), reviewer_id text NOT NULL);
ALTER TABLE looma.lead_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE looma.lead_reviews FORCE ROW LEVEL SECURITY;
CREATE POLICY review_read ON looma.lead_reviews FOR SELECT TO looma_runtime USING(EXISTS(SELECT 1 FROM looma.leads l WHERE l.id=lead_reviews.lead_id));
CREATE POLICY review_create ON looma.lead_reviews FOR INSERT TO looma_runtime WITH CHECK(reviewer_id=looma.actor() AND reviewed_at=now() AND EXISTS(SELECT 1 FROM looma.leads l WHERE l.id=lead_reviews.lead_id AND l.capture_form_id IS NOT NULL AND l.archived_at IS NULL));
GRANT SELECT(lead_id,reviewed_at) ON looma.lead_reviews TO looma_runtime;
GRANT INSERT(lead_id,reviewer_id) ON looma.lead_reviews TO looma_runtime;
COMMIT;
