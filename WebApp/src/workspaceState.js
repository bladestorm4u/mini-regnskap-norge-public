const unique = rows => [...new Map(rows.map(row=>[row.id,row])).values()];

// One outstanding invoice, queued document or independent draft = one task.
// Starting a queued document creates a linked draft, not a second notification.
export function workspaceCounts(transactions, pendingActions, inbox) {
  const queue=unique(inbox), drafts=unique(transactions.filter(row=>row.status==='draft'));
  const pending=unique(pendingActions.filter(row=>Number(row.amount)>0));
  const counts={};
  for(const [section,kind,type,actionType] of [['purchases','purchase','expense','payable'],['sales','sale','income','receivable']]){
    const files=queue.filter(row=>(row.kind??'purchase')===kind);
    const linked=new Set(files.map(row=>row.processingDraftID).filter(Boolean).map(id=>String(id).toLowerCase()));
    const sectionDrafts=drafts.filter(row=>row.type===type);
    const independentDrafts=sectionDrafts.filter(row=>!linked.has(String(row.id).toLowerCase()));
    const unpaid=pending.filter(row=>row.type===actionType);
    counts[section]={total:files.length+independentDrafts.length+unpaid.length,inbox:files.length,drafts:sectionDrafts.length,independentDrafts:independentDrafts.length,unpaid:unpaid.length};
  }
  return counts;
}

export function resolvedTheme(appearance){
  // Follow-system er fjernet: kun eksplisitt lys/mørk gjelder.
  return appearance==='dark'?'dark':'light';
}
