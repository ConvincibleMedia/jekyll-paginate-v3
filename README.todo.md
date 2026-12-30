# Roadmap

## Implemented

* Auto-created group indexes at each level of a multi-level grouping —
  shipped as opt-in `pagination.group_indexes` (`true` or
  `{per_page:, levels:}`), where the template and every intermediate
  group level paginate over the page-one pages of the groups beneath
  them. Group index pages carry `page.pagination.group_index: true`.

## Ideas for features

* `empty: false` setting to delete pagination templates that paginate over zero items.
* `num` formatting for instance to make it more I18n-friendly (1,000.00 vs 1.000,00).
* Allow page 1 to have a URL like `page/1`.
* New sorting styles: `asc:cyclic`, `asc:frequency`, `asc:zigzag` (min, max, next-min, next-max).
* Multiple paginations per template.
