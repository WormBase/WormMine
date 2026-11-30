-- Post-build clean-up of the DataSet rows, run by run_full_build.sh once after the post-processes
-- (psql -v ON_ERROR_STOP=1 -1 -v mine_url=... -f post_build_datasets.sql, on the production database only).
-- Idempotent.
--
-- 1. WormBaseAcedbConverter: the default DataSet of a wormbase-acedb source that sets no data.set. The converter
--    now creates it lazily, so a build with the current jars never has it. A build with an older converter jar
--    leaves one DataSet row without any member; it is deleted when nothing refers to it.
-- 2. "FlyMine intergenic regions": the stock create-intergenic-region-features post-process of InterMine 5.0.6
--    hard codes the title, the description, the URL and the DataSource "FlyMine" (CreateIntergenicRegionFeaturesProcess,
--    a bio-postprocess jar, not changeable from the mine). The row is renamed to "WormMine intergenic regions" and
--    attached to a DataSource "WormMine" (created when missing). The intermineobject row of every changed object is
--    rewritten too: the objectstore reads single objects from that serialised text.

DO $do$
DECLARE
  ds_id integer;
  t record;
  refs bigint;
  n bigint;
BEGIN
  FOR ds_id IN SELECT id FROM dataset WHERE name = 'WormBaseAcedbConverter' LOOP
    refs := 0;
    FOR t IN SELECT table_name FROM information_schema.columns
             WHERE column_name = 'datasets' AND table_schema = current_schema() LOOP
      EXECUTE format('SELECT count(*) FROM %I WHERE datasets = $1', t.table_name) INTO n USING ds_id;
      refs := refs + n;
    END LOOP;
    IF refs = 0 THEN
      DELETE FROM tracker WHERE objectid = ds_id;
      DELETE FROM dataset WHERE id = ds_id;
      DELETE FROM intermineobject WHERE id = ds_id;
      RAISE NOTICE 'deleted empty DataSet WormBaseAcedbConverter (id %)', ds_id;
    ELSE
      RAISE NOTICE 'DataSet WormBaseAcedbConverter (id %) has % references, kept', ds_id, refs;
    END IF;
  END LOOP;
END
$do$;

-- psql variables are not expanded inside $do$ blocks, so the URL goes through a transaction-local setting.
SELECT set_config('wormmine.mine_url', :'mine_url', true);

DO $do$
DECLARE
  rec record;
  src_id integer;
  src_url text := current_setting('wormmine.mine_url');
  new_name text := 'WormMine intergenic regions';
  new_desc text := 'Intergenic regions created by WormMine';
BEGIN
  SELECT id, version INTO rec FROM dataset WHERE name = 'FlyMine intergenic regions';
  IF NOT FOUND THEN
    RAISE NOTICE 'no FlyMine intergenic regions DataSet, nothing to do';
    RETURN;
  END IF;

  SELECT id INTO src_id FROM datasource WHERE name = 'WormMine';
  IF src_id IS NULL THEN
    SELECT max(id) + 1 INTO src_id FROM intermineobject;
    INSERT INTO datasource (id, class, name, url, description)
      VALUES (src_id, 'org.intermine.model.bio.DataSource', 'WormMine', src_url, 'WormMine data warehouse');
    INSERT INTO intermineobject (id, class, object)
      VALUES (src_id, 'org.intermine.model.bio.DataSource',
              format('$_^org.intermine.model.bio.DataSource$_^adescription$_^%s$_^aurl$_^%s$_^aname$_^%s$_^aid$_^%s',
                     'WormMine data warehouse', src_url, 'WormMine', src_id));
  END IF;

  UPDATE dataset SET name = new_name, description = new_desc, url = src_url, datasourceid = src_id
    WHERE id = rec.id;
  UPDATE intermineobject
    SET object = format('$_^org.intermine.model.bio.DataSet$_^adescription$_^%s$_^aurl$_^%s$_^aname$_^%s$_^aversion$_^%s$_^rdataSource$_^%s$_^aid$_^%s',
                        new_desc, src_url, new_name, rec.version, src_id, rec.id)
    WHERE id = rec.id;
  RAISE NOTICE 'DataSet % renamed, DataSource WormMine id %', rec.id, src_id;
END
$do$;
