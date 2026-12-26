import moment from "moment";

const DMY = "DD/MM/YYYY";

/** How a cost type counts. Stored as affects_margin plus in_unit_cost. */
export const COUNTS_AS = [
  { value: "overhead", title: "Overhead", hint: "Taken off the margin to get the profit, such as repairs, internet or a watchman's pay." },
  { value: "margin", title: "Already in the margin", hint: "Part of what each unit costs, such as truck fuel, oven fuel or drivers' pay. Shown, but not taken off a second time." },
  { value: "none", title: "Not counted", hint: "Not a cost of the bakery, such as owner drawings." },
];
export const countsAs = (type) =>
  type.affects_margin === "No" ? "none" : type.in_unit_cost ? "margin" : "overhead";
export const countsAsFields = (value) => ({
  affects_margin: value === "none" ? "No" : "Yes",
  in_unit_cost: value === "margin",
});

export const COVERS = [
  { value: "DAY", title: "One day", hint: "Counted on the day it is dated." },
  { value: "WEEK", title: "One week", hint: "Shared over 7 days." },
  { value: "MONTH", title: "One month, a regular bill", hint: "Shared over the month. If it is an overhead, the dashboard says when a month has not been entered." },
  { value: "QUARTER", title: "Three months", hint: "Shared over 3 months. Good for a big repair." },
  { value: "YEAR", title: "One year", hint: "Shared over 12 months. Good for equipment." },
];
const LENGTH = { WEEK: [7, "days"], MONTH: [1, "month"], QUARTER: [3, "months"], YEAR: [12, "months"] };

/**
 * Fills in the dates an expense of this type usually covers.
 *
 * `form.auto` remembers what was filled in, so a date the person chose is
 * never replaced. One-day types only copy the start date to an empty end.
 */
export function suggestDates(form, covers = "DAY") {
  const auto = { ...form.auto };
  const mine = (field) => !form[field] || form[field] === auto[field];

  let start = form.start_date;
  if (mine("start_date")) {
    // A month starts on the 1st; anything else starts today.
    const from = covers === "MONTH" ? moment().startOf("month") : moment();
    start = covers === "DAY" ? "" : from.format(DMY);
  }
  if (mine("end_date")) {
    const from = moment(start, DMY, true);
    form.end_date = !from.isValid() ? ""
      : covers === "DAY" ? start
      : from.add(...LENGTH[covers]).subtract(1, "day").format(DMY);
    auto.end_date = form.end_date;
  }
  if (start !== form.start_date) {
    form.start_date = start;
    auto.start_date = start;
  }
  form.auto = auto;
}
