# Excel catalog import

The administrator catalog importer accepts an `.xlsx` workbook with one worksheet and one row per product and branch. Workbooks may contain at most 32 columns and 1,000 data rows, excluding the header row. Import is create-only: existing products are not updated by this workflow.

## Columns

| Column | Required | Meaning |
| --- | --- | --- |
| `barcode` | Yes | Product barcode stored as text. Keep leading zeroes. |
| `name_ar` | Yes | Arabic product name. |
| `name_en` | Yes | English product name. |
| `category_id` | Yes | Existing category ID. |
| `branch_id` | Yes | Existing branch ID receiving the item and prices. |
| `usd_original` | Yes | USD original price, with at most two decimal places. |
| `usd_discounted` | No | Optional USD discounted price, at most two decimal places. |
| `lbp_original` | Yes | LBP original price, as a whole number. |
| `lbp_discounted` | No | Optional LBP discounted price, as a whole number. |
| `internal_code` | No | Internal product code. |
| `description` | No | Product description. |
| `subcategory_id` | No | Existing subcategory ID belonging to `category_id`. |

Every row must provide both `usd_original` and `lbp_original`. A discounted price may be blank; when supplied it must be nonnegative and no greater than its original price. Formula cells are rejected; provide literal values instead. Malformed XLSX workbooks are rejected before any rows are committed. USD values are converted exactly to cents, and LBP values remain whole LBP units. Category, subcategory, and branch IDs must already exist and refer to the appropriate records.

Imported branch items are created as unavailable. An administrator must change availability separately before customers can order the item.

## Example

| barcode | name_ar | name_en | category_id | branch_id | usd_original | usd_discounted | lbp_original | lbp_discounted | internal_code | description | subcategory_id |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- | ---: |
| `000012345678` | قهوة عربية | Arabic coffee | 12 | 4 | 3.50 |  | 315000 | 299000 | COF-01 | 250 g pack | 18 |
| `000012345678` | قهوة عربية | Arabic coffee | 12 | 9 | 3.75 | 3.25 | 337500 |  | COF-01 | 250 g pack | 18 |

The same barcode can appear for different branches to create one product with branch-specific pricing. A barcode that already exists in the catalog is rejected. Repeating a barcode for the same branch in the workbook is also rejected. Preview reports row and field errors without writing to the database. Commit revalidates the workbook and applies all valid rows together; if any row is invalid, the import is rejected without partial writes.

## Retry and file handling

The server derives a stable import reference from the workbook bytes. Keep the original workbook unchanged while retrying a request that failed before commit; editing any cell creates a different import request and should be previewed again. After a successful commit, retrying that same file returns duplicate row errors and writes nothing. Workbooks larger than 5 MiB are rejected. The server processes the upload in memory and does not persist the workbook.
