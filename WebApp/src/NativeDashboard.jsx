import React,{useEffect,useState,useRef} from 'react';
import AccountingDashboard from './AccountingDashboard.jsx';
const channel=window.webkit?.messageHandlers?.miniRegnskap;
export const nativeAvailable=Boolean(channel);
async function call(action,payload={}){const result=await channel.postMessage({action,payload});if(result?.error)throw new Error(result.error);return result;}
async function nativeFiles(files=[]){return Promise.all(files.map(async item=>{if(item.nativePath)return {nativePath:item.nativePath,name:item.name};if(!item.file)throw new Error('Velg vedlegget på nytt.');if(item.file.size>25*1024*1024)throw new Error('Vedlegget er større enn 25 MB.');const bytes=new Uint8Array(await item.file.arrayBuffer());let data='';for(let i=0;i<bytes.length;i+=8192)data+=String.fromCharCode(...bytes.subarray(i,i+8192));return {name:item.name,contentBase64:btoa(data)};}));}
export default function NativeDashboard(){
 const [state,setState]=useState(null),[error,setError]=useState('');
 const fileCache=useRef(new WeakMap()),sessionQueue=useRef(Promise.resolve());
 const prepareFiles=files=>Promise.all((files??[]).map(async file=>{
   if(file.nativePath)return {nativePath:file.nativePath,name:file.name};
   if(!file.file)throw new Error('Velg vedlegget på nytt.');
   if(!fileCache.current.has(file.file)){
     const job=nativeFiles([file]).then(files=>call('cacheEditorFiles',{files})).then(files=>files[0]).catch(error=>{fileCache.current.delete(file.file);throw error;});
     fileCache.current.set(file.file,job);
   }
   return fileCache.current.get(file.file);
 }));
 const prepareDraft=async draft=>({...draft,files:await prepareFiles(draft.files),paymentQRCode:draft.paymentQRCode?.name?(await prepareFiles([draft.paymentQRCode]))[0]:null});
 const submitDraft=async(action,draft)=>{await sessionQueue.current.catch(()=>{});return call(action,await prepareDraft(draft));};
 const saveSession=session=>{
   const task=sessionQueue.current.catch(()=>{}).then(async()=>call('saveEditorSession',{id:session.id,kind:session.kind,fields:session.fields,files:await prepareFiles(session.files),paymentQRCode:session.paymentQRCode?.name?(await prepareFiles([session.paymentQRCode]))[0]:null}));
   sessionQueue.current=task;return task;
 };
 useEffect(()=>{const update=event=>setState(event.detail);window.addEventListener('mini-regnskap-state',update);call('snapshot').then(setState).catch(e=>setError(e.message));return()=>window.removeEventListener('mini-regnskap-state',update);},[]);
 const handle=promise=>promise.catch(e=>setError(e.message));
 // FIX3-A (F25): bridge handler props are created ONCE and kept in a ref, so
 // their identity is stable across snapshot re-renders. A new inline callback
 // identity on every render re-fired downstream effects (the LINK_EXISTING
 // capacity-evaluation loop). The handlers only use module-level `call`, refs
 // and the stable setError setter, so capturing the first instances is safe.
 const handlersRef=useRef(null);
 if(!handlersRef.current){handlersRef.current={
   onLanguageChange:language=>handle(call('language',{language})),
   onAppearanceChange:appearance=>handle(call('appearance',{appearance})),
   onThemeChange:theme=>handle(call('theme',{theme})),
   onSidebarWidthChange:width=>handle(call('sidebarWidth',{width})),
   onSaveDraft:draft=>submitDraft('saveDraft',draft),
   onSaveEditorSession:saveSession,
   onPostPurchase:draft=>submitDraft('postPurchase',draft),
   onIssueInvoice:(invoice,context)=>submitDraft('issueInvoice',{...invoice,...context}),
   onExportPDF:pdf=>call('savePDF',pdf),
   onPrepareInvoiceDelivery:pdf=>call('prepareInvoiceDelivery',pdf),
   onComposeInvoiceEmail:email=>call('composeInvoiceEmail',email),
   onSwitchProfile:id=>call('profileSwitch',{id}),
   onCreateProfile:()=>call('profileCreate'),
   onArchiveProfile:id=>call('profileArchive',{id}),
   onRestoreProfile:id=>call('profileRestore',{id}),
   onPreviewTransfer:sourceSystem=>call('profilePreviewTransfer',{sourceSystem}),
   onImportTransfer:params=>call('profileImportFromSAFT',params),
   onConnectSync:()=>call('profileConnectSync'),
   onPreviewBankStatement:file=>call('previewBankStatement',file),
   onImportBankStatement:statement=>call('importBankStatement',statement),
   onMatchBankLine:match=>call('matchBankLine',match),
   onUnmatchBankLine:match=>call('unmatchBankLine',match),
   onAssignBankStatement:assignment=>call('assignBankStatement',assignment),
   onSaveCompany:company=>call('saveCompany',company),
   onSaveContact:contact=>call('saveContact',contact),
   onSaveInterestSettings:method=>call('saveInterestSettings',{method}),
   onDeleteDraft:async draft=>{await sessionQueue.current.catch(()=>{});return call('deleteDraft',{id:draft.id,type:draft.type});},
   onOpenTransaction:entry=>handle(call('openTransaction',{...entry,id:entry.id||entry.journalID||entry.journalId||entry.documentID||entry.documentId||entry.purchaseID||entry.purchaseId,journalID:entry.journalID||entry.journalId||entry.id,documentID:entry.documentID||entry.documentId||entry.invoiceId||entry.invoiceID,purchaseID:entry.purchaseID||entry.purchaseId,reference:entry.reference||entry.invoiceNumber,number:entry.number})),
   onOpenExternal:file=>handle(call('openExternal',{url:file.url,nativePath:file.nativePath,name:file.name,filename:file.filename||file.name,contentBase64:file.contentBase64})),
   onToggleEvent:(id,completed)=>handle(call('deadline',{id,completed})),
   onOpenNative:(section,period)=>handle(call('openNative',{section,...period})),
   onEnqueueFiles:async (files,kind)=>call('enqueueFiles',{kind,files:await nativeFiles(files)}),
   onStartInbox:file=>call('startInbox',{id:file.id}),
   onRemoveInbox:file=>call('removeInbox',{id:file.id}),
   onRecordVATMovement:payment=>call('vatPayment',payment),
   onCompleteVAT:period=>call('vatComplete',period),
   onPreviewSAFT:file=>call('previewSAFT',file),
   onCommitSAFT:data=>call('commitSAFT',data),
   onExportSAFT:params=>call('exportSAFT',params),
   onExportArchive:params=>call('exportArchive',params),
   onExportReportCSV:params=>call('exportReportCSV',params),
   onImportSourceArchive:()=>call('sourceArchiveImport'),
   onSourceArchiveEntries:params=>call('sourceArchiveEntries',params),
   onOpenSourceArchiveFile:params=>call('sourceArchiveOpen',params),
   onPostFreeEntry:entry=>call('postFreeEntry',entry),
   onPostExternalSale:async(payload,files)=>call('postExternalSale',{...payload,files:await nativeFiles(files||[])}),
   onGetReports:params=>call('getReports',params),
   onRecordPayment:payment=>call('recordPayment',payment),
   onNonCashCandidates:item=>call('nonCashCandidates',item),
   onPreviewNonCashSettlement:item=>call('previewNonCashSettlement',item),
   onCreateNonCashSettlement:async item=>call('createNonCashSettlement',{...item,files:await prepareFiles(item.files)}),
   onReverseNonCashSettlement:item=>call('reverseNonCashSettlement',item),
   onGetAllocationCandidates:item=>call('getAllocationCandidates',item),
   onAllocateExistingPosting:async item=>call('allocateExistingPosting',{...item,files:await prepareFiles(item.files)}),
   onEvaluateAllocationCapacity:item=>call('evaluateAllocationCapacity',item),
   onUnlinkAllocation:item=>call('unlinkAllocation',item),
   onPreviewSupplementaryClaim:claim=>call('previewSupplementaryClaim',claim),
   onCalculateLateInterest:claim=>call('calculateLateInterest',claim),
   onIssueSupplementaryClaim:async claim=>call('issueSupplementaryClaim',{...claim,files:await prepareFiles(claim.files)}),
   onReverseSupplementaryClaim:claim=>call('reverseSupplementaryClaim',claim),
   onRecordCollectionEvent:async event=>{const payload={...event,files:await prepareFiles(event.files)};if(!payload.deadline)delete payload.deadline;return call('recordCollectionWorkflowEvent',payload);},
   onRecordSecurityEvent:async event=>call('recordSecurityEvent',{...event,files:await prepareFiles(event.files)}),
   onVerifyLegacyVATOrigin:async origin=>{const payload={...origin,files:await prepareFiles(origin.files)};if(!payload.priorEventID)delete payload.priorEventID;return call('verifyLegacyVATOrigin',payload);},
   onPreviewDebtForgiveness:item=>call('previewDebtForgiveness',item),
   onCreateDebtForgiveness:async item=>call('createDebtForgiveness',{...item,files:await prepareFiles(item.files)}),
   onReverseDebtForgiveness:item=>call('reverseDebtForgiveness',item),
   onReversePayment:payment=>call('reversePayment',payment),
   onCancelPurchase:purchase=>call('cancelPurchase',purchase)
 };}
 const handlers=handlersRef.current;
  if(!state) return (
    <div className="flex min-h-screen w-full flex-col items-center justify-center bg-slate-50 p-6 text-slate-800">
      {error ? (
        <div className="max-w-md rounded-2xl border border-rose-200 bg-white p-6 shadow-xl">
          <h2 className="text-lg font-semibold text-rose-600">Kunne ikke åpne regnskapet</h2>
          <p className="mt-2 text-sm text-slate-600">{error}</p>
          <button
            onClick={() => { setError(''); call('snapshot').then(setState).catch(e => setError(e.message)); }}
            className="mt-4 rounded-lg bg-blue-600 px-4 py-2 text-sm font-medium text-white hover:bg-blue-700"
          >
            Prøv på nytt
          </button>
        </div>
      ) : (
        <div className="flex items-center gap-3 text-sm text-slate-600">
          <div className="h-5 w-5 animate-spin rounded-full border-2 border-blue-600 border-t-transparent" />
          <span>Åpner regnskapet…</span>
        </div>
      )}
    </div>
  );
 return <><AccountingDashboard key={state.profileID} {...state} {...handlers}
 />{error&&<div role="alert" className="fixed bottom-5 left-1/2 z-[200] w-[min(560px,90vw)] -translate-x-1/2 rounded-xl border border-rose-200 bg-surface p-5 text-sm leading-6 text-slate-700 shadow-xl"><p>{error}</p><button onClick={()=>setError('')} className="mt-4 rounded-lg bg-blue-600 px-4 py-2 text-xs text-white">{({no:"Lukk",en:"Close",vi:"Đóng"})[state.language]||"Lukk"}</button></div>}</>;
}
