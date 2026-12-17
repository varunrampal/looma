import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('CRM sidebar has a persistent accessible collapse control and mobile drawer',()=>{const s=read('app/dashboard/crm-client.tsx'),c=read('app/globals.css');assert.ok(s.includes('looma-sidebar-collapsed'));assert.ok(s.includes('aria-label={collapsed?"Expand sidebar":"Collapse sidebar"}'));assert.ok(s.includes('sidebar-backdrop'));assert.ok(c.includes('crm-shell.sidebar-collapsed{grid-template-columns:76px'));assert.ok(c.includes('crm-sidebar.mobile-open{display:flex;position:fixed'));});
