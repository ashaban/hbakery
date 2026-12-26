/** "1 Box = 9,000 Gram", from the stored factor (boxes in one gram). */
export function packSizeLabel (factor, humanUnit, baseUnit) {
  if (!humanUnit || !(Number(factor) > 0)) return "";
  const size = Number((1 / Number(factor)).toPrecision(10));
  return `1 ${humanUnit} = ${size.toLocaleString("en-US", { maximumFractionDigits: 4 })} ${baseUnit}`;
}
