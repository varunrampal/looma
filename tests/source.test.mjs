import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('RLS enabled and forced on all tenant tables',()=>{for(const t of ['businesses','members','leads']){assert.ok(read('db/001.sql').includes(`ALTER TABLE looma.${t} ENABLE ROW LEVEL SECURITY`));assert.ok(read('db/001.sql').includes(`ALTER TABLE looma.${t} FORCE ROW LEVEL SECURITY`))}});
test('runtime identity scoped to transaction and role checked',()=>{assert.match(read('lib/db.ts'),/set_config\('looma.actor',\$\{actor\},true\)/);assert.match(read('lib/db.ts'),/looma_runtime/)});
test('mutations derive identity on server',()=>{assert.match(read('app/dashboard/actions.ts'),/async function mutate[\s\S]*?await identity\(\)[\s\S]*?tenant\(u.id/)});
test('secrets ignored',()=>assert.match(read('.gitignore'),/\.env\*/));
