" vim-dadbod adapter for IBM DB2 via JDBC (tools/db2cli/Db2Cli.java). URL: db2://user:pass@host:port/DB
" Needs a JDK and db2jcc4.jar; override with g:db2cli_java / g:db2cli_javac / g:db2cli_jar.
let s:dir = fnamemodify(resolve(expand('<sfile>:p')), ':h:h:h:h') . '/tools/db2cli'

function! s:cmd() abort
  let java = get(g:, 'db2cli_java', 'C:/IBM/InformationServer_2/jdk32/bin/java.exe')
  let jar = get(g:, 'db2cli_jar', 'C:/IBM/InformationServer_2/ASBNode/lib/java/db2jcc4.jar')
  if !filereadable(s:dir . '/Db2Cli.class')
    let javac = get(g:, 'db2cli_javac', fnamemodify(java, ':h') . '/javac.exe')
    call system([javac, '-encoding', 'UTF-8', '-d', s:dir, s:dir . '/Db2Cli.java'])
  endif
  return [java, '-Dfile.encoding=UTF-8', '-cp', s:dir . ';' . jar, 'Db2Cli']
endfunction

function! db#adapter#db2#canonicalize(url) abort
  return a:url
endfunction

function! db#adapter#db2#interactive(url) abort
  return s:cmd() + [a:url]
endfunction

" Skip dadbod's blocking test-connect before every query (each run connects anyway).
function! db#adapter#db2#auth_input() abort
  return v:false
endfunction

function! s:save_tables(file, lines) abort
  call map(filter(a:lines, 'v:val !~# "^\\s*$"'), 'substitute(v:val, "\r$", "", "")')
  if !empty(a:lines) && a:lines[0] =~# '^\S\+\.\S\+$'
    call writefile(a:lines, a:file)
  endif
endfunction

" Listing ~15k tables takes ~10s, so cache it per URL: the first fetch blocks once,
" later ones read the file and refresh it in the background when older than a day.
function! db#adapter#db2#tables(url) abort
  let file = stdpath('cache') . '/db2_tables_' . sha256(a:url)[0:15] . '.txt'
  let cmd = db#adapter#db2#interactive(a:url) + ['-tables']
  if filereadable(file)
    if localtime() - getftime(file) > 86400
      call jobstart(cmd, {'stdout_buffered': 1, 'on_stdout': {_, data, __ -> s:save_tables(file, data)}})
    endif
    return readfile(file)
  endif
  echo 'DB2: đang tải danh sách bảng lần đầu (~10 giây, chỉ một lần)...'
  redraw
  let lines = db#systemlist(cmd)
  call s:save_tables(file, copy(lines))
  return filereadable(file) ? readfile(file) : lines
endfunction
