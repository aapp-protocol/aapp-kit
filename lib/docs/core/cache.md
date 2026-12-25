# cache

`AAPP::Cache`: what one aapp call keeps of the files it reads. Core Perl only, no kit module, so every
module may use it.

- **Parsed documents:** `doc_cached($file, $text)` gives a copy of the document kept for a file when it
  was kept from the same text, else undef; `doc_keep($file, $text, $doc)` keeps a copy. Callers always
  get copies, so a change in memory that is never saved does not reach the next read.
  - `AAPP::Doc::doc_read` reads the file every time and reuses the kept document when the text is the
    same and the document is of the module its reader gives; else it parses and keeps the result. A
    change by git, a hook, a child aapp or another session is seen at once.
  - `AAPP::Doc::save` drops the file's lines and keeps the document as written; a failed write drops
    both. `AAPP::Doc::move` drops both paths.
- **File lines:** `file_lines($path)` gives a text file's lines (no newlines), read once per call as
  UTF-8; undef when the file does not exist. It skips the read until `forget($path)`, which every writer
  of such a file calls.
- `forget($path)` drops a file's lines and document; `forget_all()` drops everything (the test runner,
  between tests).

## Tests
Run: `aapp test cache`

- `t/core/cache.t::test_doc_reused_while_text_unchanged` -> a second read of an unchanged file reuses the document without parsing
- `t/core/cache.t::test_doc_reparsed_after_outside_change` -> a file changed outside `save` is parsed again and its new text read
- `t/core/cache.t::test_doc_copy_isolated` -> a change in memory to a returned document does not reach the next read
- `t/core/cache.t::test_save_writes_through` -> after `save`, the next read gives the document as written without parsing
- `t/core/cache.t::test_forget_drops_document` -> after `forget`, the next read parses again
- `t/core/cache.t::test_file_lines_cached` -> `file_lines` reads once until `forget`; undef for a missing file
