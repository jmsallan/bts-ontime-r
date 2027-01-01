# Structure of metadata/schema.csv. No BTS data and no network.
schema <- utils::read.csv(
  testthat::test_path("..", "..", "metadata", "schema.csv"),
  colClasses = "character", na.strings = character()
)

test_that("the schema has the expected columns", {
  expect_named(
    schema,
    c("raw_name", "clean_name", "type", "unit", "description", "kept", "drop_reason")
  )
})

test_that("names are unique and clean names are in snake_case", {
  expect_false(anyDuplicated(schema$raw_name) > 0)
  expect_false(anyDuplicated(schema$clean_name) > 0)
  expect_match(schema$clean_name, "^[a-z][a-z0-9]*(_[a-z0-9]+)*$")
})

test_that("every column has a known type and a description", {
  expect_in(schema$type, c("character", "date", "integer", "logical"))
  expect_true(all(nzchar(schema$description)))
})

test_that("a column has a reason if, and only if, it is dropped", {
  expect_in(schema$kept, c("TRUE", "FALSE"))
  expect_equal(schema$kept == "FALSE", nzchar(schema$drop_reason))
})
