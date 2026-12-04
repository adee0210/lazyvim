" dadbod-ui table helpers for DB2 (adapter: autoload/db/adapter/db2.vim)
let g:db_ui_table_helpers = get(g:, 'db_ui_table_helpers', {})
let g:db_ui_table_helpers.db2 = {
      \ 'List': 'SELECT * FROM {table} FETCH FIRST 200 ROWS ONLY',
      \ 'Count': 'SELECT COUNT(*) FROM {table}',
      \ 'Columns': "SELECT COLNO, COLNAME, TYPENAME, LENGTH, SCALE, NULLS FROM SYSCAT.COLUMNS WHERE TABSCHEMA || '.' || TABNAME = '{table}' ORDER BY COLNO",
      \ }

" Default DB for every SQL buffer (:DB with no URL uses b:db, then g:db) = the first DBUI connection.
let s:conn_file = expand(get(g:, "db_ui_save_location", stdpath("data") . "/dadbod_ui") . "/connections.json")
if !exists('g:db') && filereadable(s:conn_file)
  let g:db = json_decode(join(readfile(s:conn_file), ''))[0].url
endif

" Run the statement under the cursor: from the line after the previous ';' to the next line ending in ';'.
function! s:RunStatement() abort
  let save = getpos('.')
  let s = search(';\s*\(--.*\)\=$', 'bnW', 0) + 1
  let e = search(';\s*\(--.*\)\=$', 'cnW')
  if e == 0 | let e = line('$') | endif
  while s < e && getline(s) =~# '^\s*$' | let s += 1 | endwhile
  call setpos('.', save)
  execute s . ',' . e . 'DB'
endfunction

augroup db2_sql_run
  autocmd!
  autocmd FileType sql nnoremap <buffer> <leader>r <Cmd>call <SID>RunStatement()<CR>
  autocmd FileType sql xnoremap <buffer> <leader>r :DB<CR>
  autocmd FileType sql nnoremap <buffer> <leader>R <Cmd>%DB<CR>
augroup END
