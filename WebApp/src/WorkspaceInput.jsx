import React, {useEffect,useId,useLayoutEffect,useRef,useState} from 'react';
import {createPortal} from 'react-dom';
import {CalendarDays,ChevronLeft,ChevronRight,X} from 'lucide-react';

const iso=date=>`${String(date.getFullYear()).padStart(4,'0')}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;
const parse=value=>{
  if(!/^\d{4}-\d{2}-\d{2}$/.test(value||''))return null;
  const date=new Date(`${value}T12:00:00`);
  return !Number.isNaN(date.valueOf())&&iso(date)===value?date:null;
};
const display=value=>parse(value)?value.split('-').reverse().join('.'):'';

function parseSmartDate(str, ref = new Date()) {
  if (!str || !str.trim()) return null;
  const s = str.trim();
  // Already ISO YYYY-MM-DD
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) {
    const [y, m, d] = s.split('-').map(Number);
    const date = new Date(y, m - 1, d, 12);
    if (date.getFullYear() === y && date.getMonth() === m - 1 && date.getDate() === d) {
      return s;
    }
    return null;
  }

  const curYear = ref.getFullYear();
  const curMonth = ref.getMonth() + 1;

  let day, month, year;

  // With separators: dot, slash, dash, space
  if (/[./\-\s]/.test(s)) {
    const parts = s.split(/[./\-\s]+/).filter(Boolean);
    if (parts.length === 1) {
      day = parseInt(parts[0], 10);
      month = curMonth;
      year = curYear;
    } else if (parts.length === 2) {
      day = parseInt(parts[0], 10);
      month = parseInt(parts[1], 10);
      year = curYear;
    } else if (parts.length >= 3) {
      day = parseInt(parts[0], 10);
      month = parseInt(parts[1], 10);
      let y = parseInt(parts[2], 10);
      if (parts[2].length <= 2) {
        y = y < 70 ? 2000 + y : 1900 + y;
      }
      year = y;
    }
  } else if (/^\d+$/.test(s)) {
    // Pure digits
    if (s.length === 1 || s.length === 2) {
      day = parseInt(s, 10);
      month = curMonth;
      year = curYear;
    } else if (s.length === 3) {
      const m1 = parseInt(s.slice(1, 3), 10);
      const d2 = parseInt(s.slice(0, 2), 10);
      if (m1 >= 1 && m1 <= 12) {
        day = parseInt(s[0], 10);
        month = m1;
        year = curYear;
      } else if (d2 >= 1 && d2 <= 31) {
        day = d2;
        month = parseInt(s[2], 10);
        year = curYear;
      }
    } else if (s.length === 4) {
      // 2410 -> 24.10.<curYear>
      day = parseInt(s.slice(0, 2), 10);
      month = parseInt(s.slice(2, 4), 10);
      year = curYear;
    } else if (s.length === 6) {
      // 241026 -> 24.10.2026
      day = parseInt(s.slice(0, 2), 10);
      month = parseInt(s.slice(2, 4), 10);
      const y = parseInt(s.slice(4, 6), 10);
      year = y < 70 ? 2000 + y : 1900 + y;
    } else if (s.length === 8) {
      // 24102026 -> 24.10.2026
      day = parseInt(s.slice(0, 2), 10);
      month = parseInt(s.slice(2, 4), 10);
      year = parseInt(s.slice(4, 8), 10);
    }
  }

  if (!day || !month || !year) return null;
  if (month < 1 || month > 12) return null;
  if (year < 1900 || year > 2100) return null;

  const maxDays = new Date(year, month, 0).getDate();
  if (day < 1 || day > maxDays) return null;

  const mm = String(month).padStart(2, '0');
  const dd = String(day).padStart(2, '0');
  return `${year}-${mm}-${dd}`;
}

const copy={
  nb:{open:'Velg dato',close:'Lukk kalender',previous:'Forrige måned',next:'Neste måned',today:'I dag',clear:'Tøm',invalid:'Skriv en gyldig dato som dd.mm.åååå.',range:'Datoen er utenfor tillatt periode.'},
  en:{open:'Choose date',close:'Close calendar',previous:'Previous month',next:'Next month',today:'Today',clear:'Clear',invalid:'Enter a valid date as dd.mm.yyyy.',range:'The date is outside the allowed period.'},
  vi:{open:'Chọn ngày',close:'Đóng lịch',previous:'Tháng trước',next:'Tháng sau',today:'Hôm nay',clear:'Xóa ngày',invalid:'Nhập ngày hợp lệ theo dd.mm.yyyy.',range:'Ngày nằm ngoài khoảng cho phép.'},
};

function DateInput({value='',onChange,onInput,required,min,max,disabled,className='',type,language:chosenLanguage='no',...props}) {
  const language=chosenLanguage==='en'?'en':chosenLanguage==='vi'?'vi':'nb';
  const L=copy[language];
  const locale=language==='nb'?'nb-NO':language==='en'?'en-GB':'vi-VN';
  const [raw,setRaw]=useState(()=>display(value)),[open,setOpen]=useState(false),[month,setMonth]=useState(()=>parse(value)||new Date());
  const [position,setPosition]=useState({left:12,top:12});
  const anchor=useRef(null),input=useRef(null),panel=useRef(null),trigger=useRef(null);
  const calendarID=useId();

  useEffect(()=>{
    setRaw(display(value));
    input.current?.setCustomValidity(value&&(!parse(value)||min&&value<min||max&&value>max)?L.range:'');
  },[value,min,max,language]);

  const allowed=date=>(!min||date>=min)&&(!max||date<=max);
  const emit=date=>{
    setRaw(display(date));
    input.current?.setCustomValidity('');
    onChange?.({target:{value:date},currentTarget:{value:date}});
  };

  const commitSmartInput = (text) => {
    if (!text || !text.trim()) {
      if (required) {
        input.current?.setCustomValidity(L.invalid);
      } else {
        emit('');
      }
      return;
    }
    const isoDate = parseSmartDate(text);
    if (isoDate) {
      if (!allowed(isoDate)) {
        input.current?.setCustomValidity(L.range);
      } else {
        input.current?.setCustomValidity('');
        emit(isoDate);
      }
    } else {
      input.current?.setCustomValidity(L.invalid);
    }
  };

  const close=()=>{setOpen(false);trigger.current?.focus();};
  const show=()=>{setMonth(parse(value)||new Date());setOpen(true);};

  useLayoutEffect(()=>{
    if(!open)return;
    const positionPanel=()=>{
      const rect=anchor.current.getBoundingClientRect(),height=panel.current?.offsetHeight||396,width=Math.min(344,window.innerWidth-24);
      setPosition({left:Math.max(12,Math.min(rect.left,window.innerWidth-width-12)),top:rect.bottom+height+8<=window.innerHeight?rect.bottom+8:Math.max(12,rect.top-height-8)});
    };
    positionPanel();
    const outside=event=>{if(!anchor.current?.contains(event.target)&&!panel.current?.contains(event.target))setOpen(false);};
    const key=event=>{if(event.key==='Escape'){event.preventDefault();event.stopPropagation();close();}};
    document.addEventListener('pointerdown',outside,true);document.addEventListener('keydown',key,true);
    window.addEventListener('resize',positionPanel);window.addEventListener('scroll',positionPanel,true);
    (panel.current?.querySelector('[data-selected="true"]:not(:disabled)')||panel.current?.querySelector('[data-current="true"]:not(:disabled)'))?.focus();
    return()=>{document.removeEventListener('pointerdown',outside,true);document.removeEventListener('keydown',key,true);window.removeEventListener('resize',positionPanel);window.removeEventListener('scroll',positionPanel,true);};
  },[open]);

  const first=new Date(month.getFullYear(),month.getMonth(),1,12);
  const start=new Date(first);start.setDate(first.getDate()-((first.getDay()+6)%7));
  const days=Array.from({length:42},(_,index)=>{const date=new Date(start);date.setDate(start.getDate()+index);return date;});
  const heading=new Intl.DateTimeFormat(locale,{month:'long',year:'numeric'}).format(first);
  const dayTitle=new Intl.DateTimeFormat(locale,{weekday:'long',day:'numeric',month:'long',year:'numeric'});
  const shiftMonth=step=>{const date=new Date(first);date.setMonth(date.getMonth()+step);if(date.getFullYear()>0&&date.getFullYear()<=9999)setMonth(date);};
  const iconButton='flex size-10 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-blue-500';

  return <div ref={anchor} className="relative min-w-0">
    <input
      {...props}
      ref={input}
      disabled={disabled}
      required={required}
      type="text"
      inputMode="numeric"
      placeholder="dd.mm.yyyy"
      maxLength={12}
      autoComplete="off"
      value={raw}
      aria-haspopup="dialog"
      aria-expanded={open}
      aria-controls={open?calendarID:undefined}
      className={`${className} pr-12`}
      onKeyDown={event=>{
        props.onKeyDown?.(event);
        if(event.key==='ArrowDown'&&!disabled){
          event.preventDefault();
          show();
        } else if (event.key === 'Enter') {
          event.preventDefault();
          commitSmartInput(event.currentTarget.value);
        } else if (event.key === 'Tab') {
          commitSmartInput(event.currentTarget.value);
        }
      }}
      onChange={event=>{
        const text=event.target.value;
        setRaw(text);
        if(!text){
          if (!required) emit('');
          return;
        }
        // If user typed full 10-char dd.mm.yyyy or yyyy-mm-dd
        const match=/^(\d{2})[./-](\d{2})[./-](\d{4})$/.exec(text);
        if (match || /^\d{4}-\d{2}-\d{2}$/.test(text)) {
          const date = parse(/^\d{4}-/.test(text) ? text : `${match[3]}-${match[2]}-${match[1]}`);
          if (date && allowed(iso(date))) {
            input.current?.setCustomValidity('');
            onChange?.({target:{value:iso(date)},currentTarget:{value:iso(date)}});
          }
        }
      }}
      onBlur={event=>{
        props.onBlur?.(event);
        commitSmartInput(event.target.value);
      }}
    />
    <button
      ref={trigger}
      type="button"
      disabled={disabled}
      aria-label={`${L.open}${props['aria-label']?`: ${props['aria-label']}`:''}`}
      aria-haspopup="dialog"
      aria-expanded={open}
      aria-controls={open?calendarID:undefined}
      onClick={event=>{event.preventDefault();open?close():show();}}
      className="absolute bottom-1 right-1 flex size-10 items-center justify-center rounded-lg text-slate-400 hover:bg-blue-50 hover:text-blue-600 disabled:opacity-40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-blue-500"
    >
      <CalendarDays size={20}/>
    </button>
    {open&&createPortal(<section id={calendarID} ref={panel} role="dialog" aria-label={L.open} className="fixed z-[250] w-[344px] max-w-[calc(100vw-24px)] overflow-y-auto rounded-xl border border-slate-200 bg-surface p-4 text-slate-800 shadow-2xl" style={{...position,maxHeight:'calc(100dvh - 24px)'}} onClick={event=>{event.preventDefault();event.stopPropagation();}}>
      <div className="mb-3 flex items-center justify-between gap-2"><button type="button" aria-label={L.previous} onClick={()=>shiftMonth(-1)} className={iconButton}><ChevronLeft size={20}/></button><h3 aria-live="polite" className="text-base font-semibold capitalize text-slate-900">{heading}</h3><button type="button" aria-label={L.next} onClick={()=>shiftMonth(1)} className={iconButton}><ChevronRight size={20}/></button></div>
      <div className="grid grid-cols-7 gap-1 text-center">{days.slice(0,7).map(date=><span key={date.getDay()} className="py-2 text-xs font-semibold text-slate-400">{new Intl.DateTimeFormat(locale,{weekday:'short'}).format(date).replace('.','')}</span>)}
        {days.map(date=>{const key=iso(date),selected=key===value,today=key===iso(new Date());return <button type="button" key={key} aria-label={dayTitle.format(date)} aria-pressed={selected} disabled={!allowed(key)} data-selected={selected} data-current={date.getMonth()===month.getMonth()} onClick={()=>{emit(key);close();}} onKeyDown={event=>{
          if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(event.key))return;
          event.preventDefault();const offset={ArrowLeft:-1,ArrowRight:1,ArrowUp:-7,ArrowDown:7}[event.key];
          const index=days.findIndex(day=>iso(day)===key)+offset;
          panel.current?.querySelectorAll('[data-selected]')[index]?.focus();
        }} className={`h-10 min-w-0 rounded-lg text-[15px] tabular-nums focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-blue-500 disabled:opacity-25 ${selected?'bg-blue-600 font-semibold text-white':date.getMonth()!==month.getMonth()?'text-slate-400 hover:bg-slate-100':today?'bg-blue-50 font-semibold text-blue-700 hover:bg-blue-100':'text-slate-700 hover:bg-slate-100'}`}>{date.getDate()}</button>;})}
      </div>
      <div className="mt-3 flex items-center justify-between border-t border-slate-100 pt-3 text-sm"><button type="button" disabled={!allowed(iso(new Date()))} onClick={()=>{emit(iso(new Date()));close();}} className="rounded-lg px-2 py-2 font-medium text-blue-600 hover:bg-blue-50 disabled:opacity-30">{L.today}</button><div className="flex items-center gap-1">{!required&&<button type="button" onClick={()=>{emit('');close();}} className="rounded-lg px-2 py-2 text-slate-500 hover:bg-slate-100">{L.clear}</button>}<button type="button" aria-label={L.close} onClick={close} className={iconButton}><X size={18}/></button></div></div>
    </section>,document.body)}
  </div>;
}

export default function WorkspaceInput({type,...props}) {
  return type==='date'?<DateInput {...props}/>:<input type={type} {...props}/>;
}
