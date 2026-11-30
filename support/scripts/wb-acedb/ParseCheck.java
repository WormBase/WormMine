import java.io.BufferedReader;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.util.zip.GZIPInputStream;
import org.xml.sax.SAXParseException;
import wormbase.model.parser.PackageUtils;

/**
 * Checks a prepped AceDB XML input the way WormbaseAcedbConverter.process() reads it: objects are the
 * blank-line separated paragraphs, the lines of an object are joined without separator (FileParser.getDataString),
 * the chunk goes through PackageUtils.loadXMLFrom and, when that fails, through PackageUtils.sanitizeXMLTags.
 * A chunk that fails both lands in the rejects file of the real run; here it is counted and the first ones printed.
 *
 * FileParser itself is not used: its getDataString concatenates with String + String per line, which is
 * quadratic in object size and takes hours on objects with tens of thousands of lines (Laboratory alleles,
 * Expression_cluster genes). The chunk text produced here is the same.
 *
 * usage: java -cp <classes of wormbase-acedb>:. ParseCheck file.xml[.gz]|- [maxRejectsToPrint]
 */
public class ParseCheck {
    public static void main(String[] a) throws Exception {
        InputStream in = a[0].equals("-") ? System.in : new FileInputStream(a[0]);
        if (a[0].endsWith(".gz")) in = new GZIPInputStream(in, 1 << 16);
        int show = a.length > 1 ? Integer.parseInt(a[1]) : 10;
        BufferedReader r = new BufferedReader(new InputStreamReader(in, "UTF-8"), 1 << 16);
        long objects = 0, strictOk = 0, sanitized = 0, rejected = 0;
        StringBuilder sb = new StringBuilder();
        String line;
        boolean started = false;
        while (true) {
            line = r.readLine();
            if (line != null && !line.equals("")) {
                started = true;
                sb.append(line);
                continue;
            }
            if (started) {
                String chunk = sb.toString();
                sb.setLength(0);
                started = false;
                objects++;
                try {
                    PackageUtils.loadXMLFrom(chunk);
                    strictOk++;
                } catch (SAXParseException e) {
                    try {
                        PackageUtils.loadXMLFrom(PackageUtils.sanitizeXMLTags(chunk));
                        sanitized++;
                    } catch (SAXParseException e1) {
                        rejected++;
                        if (rejected <= show) System.out.println("REJECT " + chunk.substring(0, Math.min(chunk.length(), 60)) + " :: " + e1.getMessage());
                    }
                }
            }
            if (line == null) break;
        }
        System.out.println("objects=" + objects + " strict_ok=" + strictOk + " sanitized_ok=" + sanitized + " rejected=" + rejected);
    }
}
