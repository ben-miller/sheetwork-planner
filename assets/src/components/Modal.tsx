import { useEffect } from 'react'

export function Modal({ header, width = 'w-80', gap = 'gap-2', canDismiss = true, onClose, children }: {
  header?: string
  width?: string
  gap?: string
  canDismiss?: boolean
  onClose: () => void
  children: React.ReactNode
}) {
  useEffect(() => {
    const handler = (e: KeyboardEvent) => { if (e.key === 'Escape' && canDismiss) onClose() }
    document.addEventListener('keydown', handler)
    return () => document.removeEventListener('keydown', handler)
  }, [onClose, canDismiss])

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center">
      <div className="absolute inset-0 bg-base-content/20" onMouseDown={() => canDismiss && onClose()} />
      <div className={`relative bg-base-100 rounded-2xl shadow-2xl border border-base-300 ${width} p-5 flex flex-col ${gap}`}>
        {header && <div className="font-libertinus-sans font-semibold text-base">{header}</div>}
        {children}
      </div>
    </div>
  )
}
