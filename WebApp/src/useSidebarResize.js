import {useEffect, useRef, useState} from 'react';

const storageKey = 'mini-regnskap-sidebar-width';
const minimum = 240;
const maximum = 420;
const defaultWidth = 296;
const validWidth = value => Number.isFinite(Number(value)) && Number(value) >= minimum
  ? Math.min(maximum, Number(value)) : defaultWidth;

export default function useSidebarResize(savedWidth, onSave) {
  const [preferredWidth, setPreferredWidth] = useState(() => {
    try { return validWidth(savedWidth ?? localStorage.getItem(storageKey)); }
    catch { return validWidth(savedWidth); }
  });
  const [viewportWidth, setViewportWidth] = useState(window.innerWidth);
  const [resizing, setResizing] = useState(false);
  const drag = useRef(null);
  const latestWidth = useRef(preferredWidth);
  const maxWidth = Math.max(minimum, Math.min(maximum, viewportWidth - 640));
  const width = Math.min(preferredWidth, maxWidth);
  useEffect(() => {
    const resize = () => setViewportWidth(window.innerWidth);
    window.addEventListener('resize', resize);
    return () => window.removeEventListener('resize', resize);
  }, []);
  useEffect(() => {
    if (savedWidth != null) setPreferredWidth(validWidth(savedWidth));
  }, [savedWidth]);
  const save = value => {
    try { localStorage.setItem(storageKey, String(value)); } catch { /* Native preferences also persist the width. */ }
    onSave?.(value);
  };
  const finish = event => {
    if (!drag.current || (event && drag.current.pointerID !== event.pointerId)) return;
    drag.current = null;
    setResizing(false);
    save(latestWidth.current);
  };
  const setWidth = value => {
    const next = Math.round(Math.max(minimum, Math.min(maxWidth, value)));
    latestWidth.current = next;
    setPreferredWidth(next);
    return next;
  };
  return {
    width, resizing,
    separatorProps: {
      role: 'separator', tabIndex: 0, 'aria-orientation': 'vertical',
      'aria-valuemin': minimum, 'aria-valuemax': maxWidth, 'aria-valuenow': width,
      onPointerDown: event => {
        if (event.button !== 0) return;
        event.preventDefault();
        drag.current = {pointerID: event.pointerId, x: event.clientX, width};
        latestWidth.current = width;
        event.currentTarget.setPointerCapture(event.pointerId);
        setResizing(true);
      },
      onPointerMove: event => {
        if (drag.current?.pointerID === event.pointerId) setWidth(drag.current.width + event.clientX - drag.current.x);
      },
      onPointerUp: finish, onPointerCancel: finish, onLostPointerCapture: finish,
      onKeyDown: event => {
        if (!['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(event.key)) return;
        event.preventDefault();
        const next = event.key === 'Home' ? minimum : event.key === 'End' ? maxWidth
          : width + (event.key === 'ArrowLeft' ? -16 : 16);
        save(setWidth(next));
      },
      onDoubleClick: () => save(setWidth(defaultWidth)),
    },
  };
}
