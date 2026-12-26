// The kinds of work a staff member can do. Mirrors the staff_types_known
// constraint in the database and STAFF_TYPES in backend/routes/staffs.js.
export const STAFF_TYPES = [
  { value: "production", title: "Production", color: "deep-orange" },
  { value: "driver", title: "Driver", color: "blue" },
  { value: "shopkeeper", title: "Shopkeeper", color: "purple" },
  { value: "other", title: "Other", color: "grey-darken-1" },
];

export const staffType = (value) =>
  STAFF_TYPES.find((t) => t.value === value) || { value, title: value, color: "grey" };

export const isStaffType = (staff, type) => (staff.staff_types || []).includes(type);

/**
 * Staff of one type, plus anyone in keepIds. Those are people already chosen
 * on the record being edited: hiding them would leave a bare id on screen.
 */
export function staffOfType (list, type, keepIds = []) {
  return list.filter((s) => isStaffType(s, type) || keepIds.includes(s.id));
}

/** Staff nobody has given a type yet, who are therefore missing from lists. */
export const untypedStaff = (list) => list.filter((s) => !s.staff_types?.length);
