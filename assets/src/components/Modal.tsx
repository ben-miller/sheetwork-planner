import { useEffect, useState } from 'react'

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

export function ConfirmModal({ message, confirmLabel = 'Delete', onConfirm, onCancel }: {
  message: string
  confirmLabel?: string
  onConfirm: () => void
  onCancel: () => void
}) {
  return (
    <Modal onClose={onCancel} width="w-sm max-w-sm">
      <p className="font-libertinus text-base">{message}</p>
      <div className="flex justify-end gap-2 pt-1">
        <button
          className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 hover:bg-base-200 transition-colors"
          onClick={onCancel}
        >
          Cancel
        </button>
        <button
          className="font-libertinus-sans px-3 py-1 text-sm rounded bg-error text-error-content hover:opacity-80 transition-opacity"
          onClick={onConfirm}
        >
          {confirmLabel}
        </button>
      </div>
    </Modal>
  )
}

export function useConfirm() {
  const [pending, setPending] = useState<(() => void) | null>(null)
  const confirm = (action: () => void) => setPending(() => action)
  const modal = pending
    ? <ConfirmModal
        message="Are you sure? This cannot be undone."
        onConfirm={() => { pending(); setPending(null) }}
        onCancel={() => setPending(null)}
      />
    : null
  return { confirm, modal }
}
