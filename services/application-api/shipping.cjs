'use strict';
const { requireValue: check } = require('./domain.cjs');

function normalizeProvince(value) {
  return value.toLowerCase().trim().normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd').replace(/^(tinh\s+|thanh\s+pho\s+|tp\.?\s*)/, '')
    .trim().replace(/\s+/g, ' ');
}
function regionAllowed(config, method, province) {
  const version = config.coverageVersion ?? 1;
  check(version === 1 || version === 2, 'shipping', 'Unsupported shipping coverage version');
  if (method.id === 'farm_pickup') return typeof config.pickupAddress === 'string' && !!config.pickupAddress.trim();
  if (version === 2) {
    const areas = method.provinces;
    check(Array.isArray(config.provinces) && config.provinces.length === 0 &&
      Array.isArray(areas) && areas.length > 0 && areas.length <= 100 &&
      areas.every(p => typeof p === 'string' && normalizeProvince(p)) &&
      (method.id === 'standard' || !areas.includes('*')), 'shipping', 'Invalid method-specific coverage');
    return typeof province === 'string' && !!normalizeProvince(province) &&
      areas.some(p => p === '*' || normalizeProvince(p) === normalizeProvince(province));
  }
  // Preserve legacy service areas; never silently make standard nationwide.
  check(method.provinces === undefined, 'shipping', 'Method scope requires coverage version 2');
  return Array.isArray(config.provinces) && config.provinces.some(p => typeof p === 'string' &&
    (p === '*' || (typeof province === 'string' && p.trim().toLowerCase() === province.trim().toLowerCase())));
}
module.exports = { normalizeProvince, regionAllowed };
