import React, {useState} from 'react';
import {createRoot} from 'react-dom/client';
import SupplementaryClaimForm from '../src/SupplementaryClaimForm.jsx';
import '../src/styles.css';

function Harness() {
  const [result,setResult]=useState(null);
  const [error,setError]=useState('');
  const tx={documentID:'synthetic-only',invoiceNumber:'T-100',dueDate:'2026-06-30',principalRemainingAmount:5000, payments:[],claims:[]};
  return <main><SupplementaryClaimForm transaction={tx} side="sale" language="no" today="2026-07-03" defaultDue="2026-07-17"
    inputClass="input" secondaryButtonClass="button" primaryButtonClass="button" focusClass="" money={n=>`${Number(n).toFixed(2)} kr`}
    officialRates={[{from:'2026-07-01',through:'2026-12-31',percent:12.25,source:'https://www.finanstilsynet.no/'}]}
    onCalculate={async () => ({amount:10,officialAmount:10,firstDay:'2026-07-01',lastDay:'2026-07-03',rates:[{percent:12.25,from:'2026-07-01',through:'2026-12-31',source:'https://www.finanstilsynet.no/'}]})}
    onPreview={async x => ({amount:x.interestMethod==='manual'?Number(x.amount):10,basis:x.basis,officialAmount:10,account:'8055',accountName:'Renteinntekt',debit:'1500',credit:'8055'})}
    onIssue={async x=>setResult(x)} onClose={()=>{}} onError={setError} onSuccess={()=>{}} />
    <output data-testid="result">{result?JSON.stringify({...result,files:result.files.map(f=>f.name)}):''}</output><output data-testid="error">{error}</output>
  </main>;
}
createRoot(document.getElementById('root')).render(<Harness/>);
