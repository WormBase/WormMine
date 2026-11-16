import java.io.*;
import java.lang.reflect.Method;
import java.util.*;

import org.intermine.dataconversion.ItemWriter;
import org.intermine.metadata.ClassDescriptor;
import org.intermine.metadata.InterMineModelParser;
import org.intermine.metadata.Model;
import org.intermine.modelproduction.ModelMerger;
import org.intermine.xml.full.Attribute;
import org.intermine.xml.full.Item;
import org.intermine.xml.full.ItemHelper;
import org.intermine.xml.full.Reference;
import org.intermine.xml.full.ReferenceList;

/**
 * Runs one real alliance-* converter over an input file with the mine model (plus the additions of the
 * source) and a counting ItemWriter. Reports item counts per class, how many items set each field,
 * references that point at no stored item, and duplicate keys; writes the gene identifiers per
 * organism to <outDir>/genes.tsv so they can be compared with the genes of a mine.
 *
 *   java RunAlliance <model.xml> <converter class> <input file> <outDir> [project.xml property=value ...]
 *
 * A property alliance.organisms=6239 calls setAllianceOrganisms("6239").
 */
public class RunAlliance {
    static final Map<String, Integer> classCount = new TreeMap<>();
    static final Map<String, Integer> fieldCount = new TreeMap<>();
    static final Map<String, Item> items = new LinkedHashMap<>();
    static final Map<String, List<Item>> samples = new TreeMap<>();

    static class CountingWriter implements ItemWriter {
        int n = 0;
        public Integer store(org.intermine.model.fulldata.Item fd) {
            Item item = ItemHelper.convert(fd);
            String cls = item.getClassName();
            classCount.merge(cls, 1, Integer::sum);
            for (Attribute a : item.getAttributes()) fieldCount.merge(cls + "." + a.getName(), 1, Integer::sum);
            for (Reference r : item.getReferences()) fieldCount.merge(cls + "." + r.getName() + " (ref)", 1, Integer::sum);
            for (ReferenceList c : item.getCollections()) fieldCount.merge(cls + "." + c.getName() + " (coll)", 1, Integer::sum);
            items.put(item.getIdentifier(), item);
            List<Item> s = samples.computeIfAbsent(cls, k -> new ArrayList<>());
            if (s.size() < 2) s.add(item);
            return ++n;
        }
        public void store(org.intermine.model.fulldata.ReferenceList r, Integer id) { }
        public void store(org.intermine.model.fulldata.Reference r, Integer id) { }
        public void store(org.intermine.model.fulldata.Attribute at, Integer id) { }
        public void storeAll(Collection<org.intermine.model.fulldata.Item> its) { for (org.intermine.model.fulldata.Item i : its) store(i); }
        public void close() { }
    }

    public static void main(String[] a) throws Exception {
        Model model = new InterMineModelParser().process(new FileReader(a[0]));
        Class<?> cls = Class.forName(a[1]);
        Object c = cls.getConstructor(ItemWriter.class, Model.class).newInstance(new CountingWriter(), model);
        for (int i = 4; i < a.length; i++) {
            String[] kv = a[i].split("=", 2);
            StringBuilder m = new StringBuilder("set");
            for (String part : kv[0].split("\\.")) m.append(Character.toUpperCase(part.charAt(0))).append(part.substring(1));
            cls.getMethod(m.toString(), String.class).invoke(c, kv[1]);
        }
        long t0 = System.currentTimeMillis();
        Reader in = new BufferedReader(new InputStreamReader(new FileInputStream(a[2]), "UTF-8"));
        cls.getMethod("process", Reader.class).invoke(c, in);
        cls.getMethod("close").invoke(c);
        System.out.println("converter " + cls.getSimpleName() + " " + (System.currentTimeMillis() - t0) + " ms");

        System.out.println("== items per class");
        classCount.forEach((k, v) -> System.out.printf("  %-28s %,d%n", k, v));
        System.out.println("== items setting each field");
        fieldCount.forEach((k, v) -> System.out.printf("  %-50s %,d%n", k, v));

        // references and collection members that point at no stored item
        int dangling = 0;
        Map<String, Integer> danglingBy = new TreeMap<>();
        for (Item it : items.values()) {
            for (Reference r : it.getReferences()) {
                if (!items.containsKey(r.getRefId())) { dangling++; danglingBy.merge(it.getClassName() + "." + r.getName(), 1, Integer::sum); }
            }
            for (ReferenceList l : it.getCollections()) {
                for (String id : l.getRefIds()) {
                    if (!items.containsKey(id)) { dangling++; danglingBy.merge(it.getClassName() + "." + l.getName(), 1, Integer::sum); }
                }
            }
        }
        System.out.println("== dangling references: " + dangling + " " + danglingBy);

        // duplicate keys
        Map<String, Integer> geneIds = new HashMap<>();
        Set<String> pairs = new HashSet<>();
        int dupPairs = 0;
        for (Item it : items.values()) {
            if ("Gene".equals(it.getClassName())) geneIds.merge(it.getAttribute("primaryIdentifier").getValue(), 1, Integer::sum);
            if ("Homologue".equals(it.getClassName())) {
                if (!pairs.add(it.getReference("gene").getRefId() + ">" + it.getReference("homologue").getRefId())) dupPairs++;
            }
        }
        int dupGenes = 0;
        for (int v : geneIds.values()) if (v > 1) dupGenes++;
        System.out.println("== duplicate Gene primaryIdentifier: " + dupGenes + ", duplicate Homologue gene>homologue pairs: " + dupPairs);

        new File(a[3]).mkdirs();
        try (PrintWriter p = new PrintWriter(new File(a[3], "genes.tsv"))) {
            for (Item it : items.values()) {
                if (!"Gene".equals(it.getClassName())) continue;
                Item org = items.get(it.getReference("organism").getRefId());
                p.println(it.getAttribute("primaryIdentifier").getValue() + "\t" + org.getAttribute("taxonId").getValue());
            }
        }
        System.out.println("== samples");
        for (Map.Entry<String, List<Item>> e : samples.entrySet()) {
            if (e.getKey().equals("Gene") || e.getKey().equals("Organism")) continue;
            for (Item it : e.getValue()) System.out.println("  " + it.toString().replaceAll("\\s+", " "));
        }
    }
}
