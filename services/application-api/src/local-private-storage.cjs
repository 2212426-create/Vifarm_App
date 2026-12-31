'use strict';
const fs=require('node:fs/promises');
const {constants}=require('node:fs');
const path=require('node:path');
const workspaceRoot=path.resolve(__dirname,'../../..');
function outsideWorkspace(root){
  const relative=path.relative(workspaceRoot,root);
  if(relative===''||(!relative.startsWith('..'+path.sep)&&relative!=='..'&&!path.isAbsolute(relative))) throw Error('Local private storage must be outside the project workspace');
}

function safeObjectPath(value){
  if(typeof value!=='string'||!value||value.includes('\\')||value.includes('\0')||path.posix.isAbsolute(value)) throw Object.assign(Error('Invalid private object path'),{code:'invalid-object-path'});
  const parts=value.split('/');
  if(parts.some(p=>!p||p==='.'||p==='..'||!/^[A-Za-z0-9_.-]+$/.test(p))) throw Object.assign(Error('Invalid private object path'),{code:'invalid-object-path'});
  return parts.join('/');
}

class LocalPrivateStorage {
  constructor(root){
    if(typeof root!=='string'||!path.isAbsolute(root)) throw Error('VIFARM_LOCAL_PRIVATE_STORAGE_DIR must be an absolute path');
    this.root=path.resolve(root);
    outsideWorkspace(this.root);
  }
  async assertRoot(){
    const info=await fs.lstat(this.root);
    if(!info.isDirectory()||info.isSymbolicLink()) throw Error('Private storage root must be a real directory');
    outsideWorkspace(await fs.realpath(this.root));
    await fs.access(this.root,constants.R_OK|constants.W_OK);
  }
  async getMetadata(){await this.assertRoot();return [{iamConfiguration:{publicAccessPrevention:'enforced',uniformBucketLevelAccess:{enabled:true}},name:'local-private-storage'}];}
  file(objectPath){
    const relative=safeObjectPath(objectPath), root=this.root, filePath=path.resolve(root,relative), metaPath=filePath+'.meta.json';
    if(filePath!==root&&!filePath.startsWith(root+path.sep)) throw Object.assign(Error('Private path escaped root'),{code:'invalid-object-path'});
    return {
      save:async(bytes,options={})=>{
        if(!Buffer.isBuffer(bytes)&&!(bytes instanceof Uint8Array)) throw Error('Local private storage requires bytes');
        if(options.preconditionOpts?.ifGenerationMatch!==0) throw Error('Local private storage requires create-only precondition');
        await this.assertRoot();
        await fs.mkdir(path.dirname(filePath),{recursive:true});
        const content=Buffer.from(bytes), metadata={size:content.length,metadata:{...(options.metadata?.metadata??{})},contentType:options.metadata?.contentType??'application/octet-stream',cacheControl:options.metadata?.cacheControl??'private, no-store'};
        let dataHandle,metadataHandle,ownsData=false,ownsMetadata=false;
        try{
          // Exclusive creation is the precondition; a preceding stat+rename
          // permits concurrent writers to replace an immutable object.
          dataHandle=await fs.open(filePath,'wx');ownsData=true;
          await dataHandle.writeFile(content);await dataHandle.sync();await dataHandle.close();dataHandle=null;
          metadataHandle=await fs.open(metaPath,'wx');ownsMetadata=true;
          await metadataHandle.writeFile(JSON.stringify(metadata));await metadataHandle.sync();await metadataHandle.close();metadataHandle=null;
        }catch(e){
          await Promise.all([dataHandle?.close().catch(()=>{}),metadataHandle?.close().catch(()=>{})]);
          if(ownsMetadata)await fs.unlink(metaPath).catch(()=>{});
          if(ownsData)await fs.unlink(filePath).catch(()=>{});
          if(!ownsData&&e.code==='EEXIST')throw Object.assign(Error('Object already exists'),{code:412});
          throw e;
        }
      },
      getMetadata:async()=>{await this.assertRoot();const [stat,raw]=await Promise.all([fs.stat(filePath),fs.readFile(metaPath,'utf8')]);const m=JSON.parse(raw);return [{...m,size:stat.size}];},
      download:async()=>{await this.assertRoot();return [await fs.readFile(filePath)];},
    };
  }
}
function createLocalPrivateStorageFromEnv(env=process.env){
  if(env.VIFARM_PRIVATE_STORAGE_PROVIDER!=='local') return null;
  if(env.VIFARM_LOCAL_RUNTIME!=='true') throw Error('Local private storage is restricted to explicit local runtime');
  if(!env.VIFARM_LOCAL_PRIVATE_STORAGE_DIR) throw Error('VIFARM_LOCAL_PRIVATE_STORAGE_DIR is required for local private storage');
  return new LocalPrivateStorage(env.VIFARM_LOCAL_PRIVATE_STORAGE_DIR);
}
module.exports={LocalPrivateStorage,createLocalPrivateStorageFromEnv,safeObjectPath};
