import Decimal from 'decimal.js';

type DecimalValue = Decimal | string | number;
type DecimalLike = { toString(): string };
type NullableDecimalValue = DecimalValue | DecimalLike | null | undefined;

export function toDecimal(value: DecimalValue): Decimal {
  if (value instanceof Decimal) return value;
  return new Decimal(value);
}

/**
 * Safely converts any database decimal value (including Prisma's Decimal or
 * null) without routing it through a JavaScript number first.
 */
export function toDecimalOrZero(value: NullableDecimalValue): Decimal {
  if (value === null || value === undefined) return new Decimal(0);
  if (value instanceof Decimal) return value;
  if (typeof value === 'number') return new Decimal(value);
  return new Decimal(value.toString());
}

export function toString(value: DecimalValue): string {
  return toDecimal(value).toFixed(2);
}

/**
 * An amount for messages the server writes itself, to the centavo (half up)
 * and grouped by thousands: ₱8,000.00. The app shows the same format.
 */
export function pesos(value: DecimalValue): string {
  const rounded = toDecimal(value).toDecimalPlaces(2, Decimal.ROUND_HALF_UP);
  const [whole, cents] = rounded.abs().toFixed(2).split('.');
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  // A tiny negative rounds to -0.00; show it as plain ₱0.00, never "-₱0.00".
  return `${rounded.isNegative() && !rounded.isZero() ? '-' : ''}₱${grouped}.${cents}`;
}

/**
 * Part ÷ whole × 100 to one decimal, rounded down, so 100 is shown only when
 * the whole is really reached: ₱9,996 of ₱10,000 is 99.9%, never 100%.
 */
export function percentRoundedDown(part: DecimalValue, whole: DecimalValue): number {
  const total = toDecimal(whole);
  if (!total.gt(0)) return 0;
  return toDecimal(part).div(total).times(100).toDecimalPlaces(1, Decimal.ROUND_DOWN).toNumber();
}

export function sumDecimals(values: DecimalValue[]): Decimal {
  return values.reduce<Decimal>((sum, v) => sum.plus(toDecimal(v)), new Decimal(0));
}

export function averageDecimals(values: DecimalValue[]): Decimal | null {
  if (values.length === 0) return null;
  return sumDecimals(values).div(values.length);
}

export function weightedAverage(
  values: { value: DecimalValue; weight: number }[]
): Decimal | null {
  if (values.length === 0) return null;
  const totalWeight = values.reduce((sum, v) => sum + v.weight, 0);
  if (totalWeight === 0) return null;
  const weightedSum = values.reduce<Decimal>(
    (sum, v) => sum.plus(toDecimal(v.value).times(v.weight)),
    new Decimal(0)
  );
  return weightedSum.div(totalWeight);
}
