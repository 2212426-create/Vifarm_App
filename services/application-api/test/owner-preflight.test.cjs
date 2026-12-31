'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const {safe}=require('../../../scripts/firebase/vifarm_production_owner_preflight.cjs');
test('owner preflight distinguishes authentication, permission, disabled API and network failures',()=>{
  for(const [error,category] of [
    [{response:{status:401}},'authentication'],
    [{response:{status:400,data:{error:'invalid_grant'}}},'authentication'],
    [{response:{status:403}},'permission'],
    [{response:{status:403,data:{error:{details:[{reason:'SERVICE_DISABLED'}]}}}},'service-disabled'],
    [{response:{status:404}},'not-found'],[{code:'ENOTFOUND'},'network'],[{code:'EPERM'},'local-access-restriction']
  ]) assert.equal(safe(error).category,category);
});
test('owner preflight never exports raw provider errors, credentials or arbitrary codes',()=>{
  const result=safe({message:'secret',code:'secret',config:{headers:{Authorization:'secret'}},response:{status:403,data:{error:{message:'secret',details:[{reason:'secret'}]}}}});
  assert.equal(JSON.stringify(result).includes('secret'),false);
  assert.deepEqual(result,{status:403,code:undefined,category:'permission'});
});
