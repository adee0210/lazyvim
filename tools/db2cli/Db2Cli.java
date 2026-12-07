import java.io.*;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.sql.*;
import java.util.*;

// DB2 runner for vim-dadbod: java Db2Cli db2://user:pass@host:port/DB [-tables]
// Reads SQL from stdin. Statements split on ';' (or on '@' if a line ends with '@', for CREATE PROCEDURE).
// CALL x(?, ?) registers every ? as an OUT VARCHAR and prints its value.
public class Db2Cli {
    static final int MAX_ROWS = 1000, MAX_W = 60;

    public static void main(String[] a) throws Exception {
        System.setProperty("line.separator", "\n");  // Windows "\r\n" shows as ^M in the dbout buffer
        PrintStream out = new PrintStream(new FileOutputStream(FileDescriptor.out), true, "UTF-8");
        String u = a[0].replaceFirst("^db2:(//)?", "");
        String cred = u.contains("@") ? u.substring(0, u.lastIndexOf('@')) : "";
        String hostDb = u.substring(u.lastIndexOf('@') + 1).replaceFirst("\\?.*$", "");
        String user = URLDecoder.decode(cred.contains(":") ? cred.substring(0, cred.indexOf(':')) : cred, "UTF-8");
        String pw = cred.contains(":") ? URLDecoder.decode(cred.substring(cred.indexOf(':') + 1), "UTF-8") : System.getenv("DB2_PASSWORD");
        try (Connection c = DriverManager.getConnection("jdbc:db2://" + hostDb, user, pw)) {
            if (a.length > 1 && a[1].equals("-tables")) {
                try (Statement s = c.createStatement(); ResultSet r = s.executeQuery(
                        "SELECT RTRIM(TABSCHEMA) || '.' || TABNAME FROM SYSCAT.TABLES WHERE TABSCHEMA NOT LIKE 'SYS%' AND TYPE IN ('T','V') ORDER BY 1")) {
                    while (r.next()) out.println(r.getString(1));
                }
                return;
            }
            String sql = new String(readAll(System.in), StandardCharsets.UTF_8);
            for (String st : split(sql)) run(c, st, out);
        }
    }

    static byte[] readAll(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        for (int n; (n = in.read(buf)) > 0; ) b.write(buf, 0, n);
        return b.toByteArray();
    }

    // Split on delimiter outside quotes and -- / /* */ comments; drop comment-only pieces.
    static List<String> split(String sql) {
        char d = sql.matches("(?s).*@\\s*(\\r?\\n|$).*") ? '@' : ';';
        List<String> res = new ArrayList<>();
        StringBuilder cur = new StringBuilder();
        boolean code = false;
        for (int i = 0; i < sql.length(); i++) {
            char ch = sql.charAt(i);
            if (ch == '-' && i + 1 < sql.length() && sql.charAt(i + 1) == '-') {
                int e = sql.indexOf('\n', i); if (e < 0) e = sql.length();
                cur.append(sql, i, e); i = e - 1; continue;
            }
            if (ch == '/' && i + 1 < sql.length() && sql.charAt(i + 1) == '*') {
                int e = sql.indexOf("*/", i + 2); e = e < 0 ? sql.length() : e + 2;
                cur.append(sql, i, e); i = e - 1; continue;
            }
            if (ch == '\'' || ch == '"') {
                int e = i + 1;
                while (e < sql.length()) { if (sql.charAt(e) == ch) { if (e + 1 < sql.length() && sql.charAt(e + 1) == ch) e += 2; else break; } else e++; }
                cur.append(sql, i, Math.min(e + 1, sql.length())); i = e; code = true; continue;
            }
            if (ch == d) { if (code) res.add(cur.toString().trim()); cur.setLength(0); code = false; continue; }
            if (!Character.isWhitespace(ch)) code = true;
            cur.append(ch);
        }
        if (code) res.add(cur.toString().trim());
        return res;
    }

    static void run(Connection c, String st, PrintStream out) {
        String head = st.replaceAll("(?s)^(\\s*(--[^\\n]*\\n|/\\*.*?\\*/))*\\s*", "");
        long t = System.currentTimeMillis();
        try {
            if (head.regionMatches(true, 0, "CALL", 0, 4) && st.contains("?")) {
                try (CallableStatement cs = c.prepareCall(st)) {
                    int n = cs.getParameterMetaData().getParameterCount();
                    for (int i = 1; i <= n; i++) cs.registerOutParameter(i, Types.VARCHAR);
                    boolean rs = cs.execute();
                    for (int i = 1; i <= n; i++) out.println("OUT " + i + " = " + cs.getString(i));
                    results(cs, rs, out);
                }
            } else {
                try (Statement s = c.createStatement()) { results(s, s.execute(st), out); }
            }
            out.println("(" + (System.currentTimeMillis() - t) + " ms)\n");
        } catch (SQLException e) {
            out.println("ERROR: " + e.getMessage() + "\n  in: " + head.split("\\n")[0] + "\n");
        }
    }

    static void results(Statement s, boolean rs, PrintStream out) throws SQLException {
        while (true) {
            if (rs) try (ResultSet r = s.getResultSet()) { table(r, out); }
            else { int n = s.getUpdateCount(); if (n < 0) break; out.println(n + " row(s) affected"); }
            rs = s.getMoreResults();
        }
    }

    static void table(ResultSet r, PrintStream out) throws SQLException {
        ResultSetMetaData m = r.getMetaData();
        int n = m.getColumnCount();
        List<String[]> rows = new ArrayList<>();
        String[] h = new String[n];
        for (int i = 0; i < n; i++) h[i] = m.getColumnLabel(i + 1);
        rows.add(h);
        boolean more = false;
        while (r.next()) {
            if (rows.size() > MAX_ROWS) { more = true; break; }
            String[] v = new String[n];
            for (int i = 0; i < n; i++) {
                String x = r.getString(i + 1);
                // NFC: decomposed Vietnamese (base + combining mark) would count 2 chars but show as 1 column.
                x = x == null ? "NULL" : java.text.Normalizer.normalize(x, java.text.Normalizer.Form.NFC).replaceAll("[\\r\\n\\t]+", " ");
                v[i] = x.length() > MAX_W ? x.substring(0, MAX_W - 1) + "~" : x;
            }
            rows.add(v);
        }
        int[] w = new int[n];
        for (String[] v : rows) for (int i = 0; i < n; i++) w[i] = Math.max(w[i], v[i].length());
        for (int k = 0; k < rows.size(); k++) {
            StringBuilder b = new StringBuilder();
            for (int i = 0; i < n; i++) b.append(i > 0 ? " | " : "").append(String.format("%-" + Math.max(w[i], 1) + "s", rows.get(k)[i]));
            out.println(b.toString().replaceAll("\\s+$", ""));
            if (k == 0) { StringBuilder s = new StringBuilder(); for (int i = 0; i < n; i++) s.append(i > 0 ? "-+-" : "").append(String.join("", Collections.nCopies(Math.max(w[i], 1), "-"))); out.println(s); }
        }
        out.println((rows.size() - 1) + " row(s)" + (more ? " (cắt ở " + MAX_ROWS + " dòng)" : ""));
    }
}
