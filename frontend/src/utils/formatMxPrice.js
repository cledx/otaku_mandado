/** Formats mx_price (MXN, rounded on the server) for display. */
export function formatMxPrice(mxPrice) {
  if (mxPrice == null || mxPrice === '') return '$0'
  const n = Number(mxPrice)
  if (Number.isNaN(n)) return String(mxPrice)
  return new Intl.NumberFormat('es-MX', {
    style: 'currency',
    currency: 'MXN',
    maximumFractionDigits: 0,
    minimumFractionDigits: 0,
  }).format(n)
}
