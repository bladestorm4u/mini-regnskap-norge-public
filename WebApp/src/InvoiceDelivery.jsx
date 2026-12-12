import React, {useState} from 'react';
import {ArrowLeft, Download, FileText, Mail} from 'lucide-react';
import {invoiceEmailTemplate} from './invoiceEmail.js';

export default function InvoiceDelivery({delivery, t, onDownload, onCompose, clients=[]}) {
  const [view,setView]=useState('options');
  const [email,setEmail]=useState(()=>invoiceEmailTemplate(delivery.invoice));
  const [client,setClient]=useState(clients[0]?.id || 'apple-mail');
  const [busy,setBusy]=useState(false),[error,setError]=useState(''),[opened,setOpened]=useState(false);
  const run=async action=>{if(busy)return;setBusy(true);setError('');try{await action();}catch(e){setError(e.message);}finally{setBusy(false);}};
  const button='inline-flex items-center justify-center gap-2 rounded-lg px-4 py-3 text-sm font-medium disabled:opacity-50';
  const field='w-full rounded-lg border border-slate-200 bg-surface px-3 py-2.5 text-sm text-slate-800 outline-none focus:border-blue-500 focus:ring-4 focus:ring-blue-500/10';
  return <div className="space-y-5">
    <div className="flex items-center gap-3 rounded-xl border border-emerald-100 bg-emerald-50 p-4 text-emerald-700"><FileText size={22} className="shrink-0"/><div><p className="font-medium">{t('Hóa đơn {0} đã phát hành',{0:delivery.invoice.number})}</p><p className="mt-1 text-sm">{delivery.invoice.customer.name}</p></div></div>
    {view==='options' ? <div className="grid gap-3 sm:grid-cols-2">
      <button disabled={busy||!onCompose} onClick={()=>setView('email')} className="flex flex-col items-start gap-3 rounded-xl border border-slate-200 p-5 text-left transition hover:border-blue-300 hover:bg-blue-50 disabled:opacity-50"><Mail size={24} className="text-blue-600"/><span className="font-medium">{t('Gửi email')}</span><span className="text-sm leading-6 text-slate-500">{t('Email có sẵn nội dung và PDF đính kèm.')}</span></button>
      <button disabled={busy} onClick={()=>run(()=>onDownload(delivery.pdf))} className="flex flex-col items-start gap-3 rounded-xl border border-slate-200 p-5 text-left transition hover:border-blue-300 hover:bg-blue-50 disabled:opacity-50"><Download size={24} className="text-blue-600"/><span className="font-medium">{t('Tải PDF')}</span><span className="text-sm leading-6 text-slate-500">{delivery.pdf.filename}</span></button>
    </div> : <form className="space-y-4" onSubmit={event=>{event.preventDefault();run(async()=>{await onCompose({...email,client,documentID:delivery.invoice.id});setOpened(true);});}}>
      <button type="button" onClick={()=>setView('options')} className="flex items-center gap-2 text-sm text-slate-500 hover:text-blue-600"><ArrowLeft size={16}/>{t('Quay lại')}</button>
      <label className="block space-y-2 text-sm text-slate-500"><span>{t('Email khách hàng')}</span><input type="email" required autoComplete="email" maxLength={254} value={email.recipient} onChange={e=>setEmail({...email,recipient:e.target.value})} className={field}/></label>
      <label className="block space-y-2 text-sm text-slate-500"><span>{t('Tiêu đề email')}</span><input required maxLength={300} value={email.subject} onChange={e=>setEmail({...email,subject:e.target.value})} className={field}/></label>
      <label className="block space-y-2 text-sm text-slate-500"><span>{t('Nội dung email')}</span><textarea required rows={10} maxLength={20000} value={email.body} onChange={e=>setEmail({...email,body:e.target.value})} className={`${field} resize-y leading-6`}/></label>
      <div className="flex flex-wrap items-center justify-between gap-2 text-sm"><span className="flex items-center gap-2 text-slate-500"><FileText size={16}/>{delivery.pdf.filename}</span><button type="button" onClick={()=>{setEmail(invoiceEmailTemplate(delivery.invoice));setOpened(false);}} className="text-blue-600">{t('Khôi phục nội dung mẫu')}</button></div>
      <label className="block space-y-2 text-sm text-slate-500"><span>{t('Mở bằng')}</span><select value={client} onChange={e=>{setClient(e.target.value);setOpened(false);}} className={field}>{clients.map(item=><option key={item.id} value={item.id}>{item.name}</option>)}</select></label>
      {client==='outlook'&&<div className="space-y-3 rounded-lg border border-amber-200 bg-amber-50 p-4 text-sm leading-6 text-amber-900">
        <p>{t('Outlook không tự đính kèm PDF trên máy này. Hãy lưu PDF rồi đính kèm vào bản nháp trước khi gửi.')}</p>
        <button type="button" disabled={busy} onClick={()=>run(()=>onDownload(delivery.pdf))} className="inline-flex items-center gap-2 rounded-lg border border-amber-300 bg-white px-3 py-2 font-medium hover:bg-amber-100 disabled:opacity-50"><Download size={16}/>{t('Lưu PDF để đính kèm')}</button>
      </div>}
      <p className="text-sm leading-6 text-slate-500">{t('Kiểm tra rồi nhấn Gửi trong ứng dụng email.')}</p>
      {opened&&<p role="status" className="rounded-lg bg-blue-50 p-3 text-sm text-blue-700">{t(client==='outlook'?'Bản nháp đã mở. Kiểm tra và đính kèm PDF trước khi gửi. Hóa đơn chưa được đánh dấu đã gửi.':'Đã mở bản nháp email. Hóa đơn chưa được đánh dấu đã gửi.')}</p>}
      <button type="submit" disabled={busy||!clients.length} className={`${button} w-full bg-blue-600 text-white hover:bg-blue-700`}><Mail size={16}/>{busy?t('Đang mở…'):t('Mở bản nháp email')}</button>
    </form>}
    {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm leading-6 text-rose-700">{t(error)}</p>}
  </div>;
}
