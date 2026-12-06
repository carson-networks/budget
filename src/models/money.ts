const currencyFormatter = new Intl.NumberFormat(undefined, {
  style: "currency",
  currency: "USD",
  minimumFractionDigits: 2,
  maximumFractionDigits: 2,
});

/**
 * Formats a decimal string amount (e.g. from the API) for display. Non-finite
 * values fall back to the original string.
 */
export function formatCurrency(decimalString: string): string {
  const n = Number.parseFloat(decimalString);
  if (Number.isFinite(n)) {
    return currencyFormatter.format(n);
  }
  return decimalString;
}

/**
 * Formats a transaction amount for display: positives get an explicit `+`
 * (e.g. `+$100.00`), negatives and zero show the unsigned magnitude
 * (e.g. `$100.00` / `$0.00`). Non-finite values fall back to the original string.
 */
export function formatSignedCurrency(decimalString: string): string {
  const n = Number.parseFloat(decimalString);
  if (!Number.isFinite(n)) {
    return decimalString;
  }
  const magnitude = currencyFormatter.format(Math.abs(n));
  return n > 0 ? `+${magnitude}` : magnitude;
}

/**
 * Truncates a decimal string to at most two digits after the decimal point.
 * Leaves values without a decimal point unchanged (including partial input).
 */
export function truncateToTwoDecimals(value: string): string {
  const dot = value.indexOf(".");
  if (dot === -1) return value;
  return value.slice(0, dot + 3);
}

/**
 * Mirrors server UpdateAccount: when starting balance changes,
 * `balance += (newStarting − oldStarting)`.
 */
export function balanceAfterStartingChange(
  currentBalance: string,
  oldStartingBalance: string,
  newStartingBalance: string,
): string {
  if (oldStartingBalance === newStartingBalance) {
    return currentBalance;
  }
  const balance = Number.parseFloat(currentBalance);
  const oldStarting = Number.parseFloat(oldStartingBalance);
  const newStarting = Number.parseFloat(newStartingBalance);
  if (
    !Number.isFinite(balance) ||
    !Number.isFinite(oldStarting) ||
    !Number.isFinite(newStarting)
  ) {
    return currentBalance;
  }
  const next = balance + (newStarting - oldStarting);
  return next.toFixed(2);
}

/**
 * Computes available credit for a liability account: `creditLimit - balance`.
 * Per the sync contract, liability balances are positive when owed and negative
 * for credits/overpayments. Returns `undefined` when `creditLimit` is unset or
 * either value is non-finite.
 */
export function availableCredit(
  creditLimit: string | undefined,
  balance: string,
): string | undefined {
  if (!creditLimit) {
    return undefined;
  }
  const limit = Number.parseFloat(creditLimit);
  const owed = Number.parseFloat(balance);
  if (!Number.isFinite(limit) || !Number.isFinite(owed)) {
    return undefined;
  }
  return (limit - owed).toFixed(2);
}
