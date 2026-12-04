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

function! db#adapter#db2#tables(url) abort
  return db#systemlist(db#adapter#db2#interactive(a:url) + ['-tables'])
endfunction
