package com.sunvine.scanner;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import java.util.zip.ZipOutputStream;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.transform.TransformerFactory;
import javax.xml.transform.dom.DOMSource;
import javax.xml.transform.stream.StreamResult;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.Node;
import org.w3c.dom.NodeList;

/** Populate the reviewed Excel package in place, using only platform APIs. */
final class MasterWorkbook {
    static final int MAX_TEMPLATE_BYTES = 1_000_000;
    private static final String HASH = "b19f0530138fa6b6566452d45bcff16dda716986741524ae65e128a4fc8fcbf1";
    private static final String XML = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
    private static final Pattern CHARACTER_REFERENCE = Pattern.compile("&#(x[0-9a-fA-F]+|[0-9]+);");

    static byte[] populate(byte[] template, List<?> inward, List<?> outward, String warehouse) throws Exception {
        byte[] hash = MessageDigest.getInstance("SHA-256").digest(template);
        StringBuilder hex = new StringBuilder();
        for (byte b : hash) hex.append(String.format(Locale.ROOT, "%02x", b & 255));
        if (!HASH.contentEquals(hex)) {
            throw new IllegalArgumentException("The bundled workbook template is invalid.");
        }
        Map<String, byte[]> parts = new LinkedHashMap<>();
        try (ZipInputStream zip = new ZipInputStream(new ByteArrayInputStream(template))) {
            for (ZipEntry entry; (entry = zip.getNextEntry()) != null;) {
                parts.put(entry.getName(), copy(zip));
            }
        }
        // The bundled template already has its original data removed. Keep
        // the shared string table exactly as packaged, including its Unicode labels.
        boolean outwardFirst = inward.isEmpty() && !outward.isEmpty();
        if (outwardFirst) {
            String name = "xl/workbook.xml";
            Document workbook = parse(parts.get(name));
            first(workbook, "workbookView").setAttribute("activeTab", "1");
            parts.put(name, serialize(workbook));
        }
        for (int i = 1; i <= 2; i++) {
            String name = "xl/worksheets/sheet" + i + ".xml";
            Document sheet = parse(parts.get(name));
            if (i == 1) populateMovements(sheet, inward, true, warehouse);
            if (i == 2) populateMovements(sheet, outward, false, warehouse);
            if (outwardFirst) {
                Element view = first(sheet, "sheetView");
                if (i == 1) view.removeAttribute("tabSelected");
                else view.setAttribute("tabSelected", "1");
            }
            parts.put(name, serialize(sheet));
        }

        ByteArrayOutputStream output = new ByteArrayOutputStream();
        try (ZipOutputStream zip = new ZipOutputStream(output)) {
            for (Map.Entry<String, byte[]> part : parts.entrySet()) {
                zip.putNextEntry(new ZipEntry(part.getKey()));
                zip.write(part.getValue());
                zip.closeEntry();
            }
        }
        return output.toByteArray();
    }

    static byte[] copy(java.io.InputStream input) throws IOException {
        ByteArrayOutputStream result = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        for (int size; (size = input.read(buffer)) != -1;) {
            if (result.size() + size > MAX_TEMPLATE_BYTES) throw new IOException("Workbook template is too large.");
            result.write(buffer, 0, size);
        }
        return result.toByteArray();
    }

    private static void populateMovements(Document sheet, List<?> movements, boolean inward, String warehouse)
        throws Exception {
        if (movements.size() > 16383) throw new IOException("Too many batch columns.");
        Element data = first(sheet, "sheetData");
        List<Element> sheetRows = new ArrayList<>();
        NodeList original = data.getElementsByTagNameNS(XML, "row");
        for (int i = 0; i < original.getLength(); i++) sheetRows.add((Element)original.item(i));
        Element remarks = sheetRows.get(10);
        Element inserted = (Element)remarks.cloneNode(true);
        data.insertBefore(inserted, sheetRows.get(11));
        sheetRows.add(11, inserted);
        for (int i = 11; i < sheetRows.size(); i++) {
            Element row = sheetRows.get(i);
            row.setAttribute("r", Integer.toString(i + 1));
            NodeList cells = row.getElementsByTagNameNS(XML, "c");
            for (int j = 0; j < cells.getLength(); j++)
                ((Element)cells.item(j)).setAttribute("r", columnName(j) + (i + 1));
        }
        if (inward) {
            label(sheet, sheetRows.get(3), "Invoice / Challan No.");
            label(sheet, inserted, "Vehicle No.");
        } else {
            label(sheet, inserted, "Location");
        }
        int totalRow = 13;
        int templateRows = sheetRows.size();
        Element lastTemplate = sheetRows.get(templateRows - 1);
        List<Element> columnStyles = new ArrayList<>();
        for (Element row : sheetRows) {
            NodeList cells = row.getElementsByTagNameNS(XML,"c");
            columnStyles.add((Element)cells.item(cells.getLength()-1));
        }
        int width = Math.max(14, movements.size());
        String lastColumn = columnName(width);
        first(sheet,"dimension").setAttribute("ref","A1:"+lastColumn+"97");
        NodeList widths = sheet.getElementsByTagNameNS(XML,"col");
        Element lastColDef = (Element)widths.item(widths.getLength()-1);
        lastColDef.setAttribute("max",Integer.toString(width+1));
        if (!inward) lastColDef.setAttribute("width","38");
        for (int i=0; i<width; i++) {
            String col = columnName(i+1);
            Map<?,?> movement = i<movements.size() ? (Map<?,?>)movements.get(i) : null;
            List<?> serials = movement==null ? java.util.Collections.emptyList()
                : (List<?>)((!inward && movement.get("serial_labels") instanceof List<?>)
                    ? movement.get("serial_labels")
                    : movement.get("serials"));
            if (serials.size()>1048576-totalRow) throw new IOException("Too many serials in a batch.");
            List<Object> headers = new ArrayList<>();
            if (movement!=null) {
                headers.add(formatDate((String)movement.get("date")));
                headers.addAll((List<?>)movement.get("metadata"));
                headers.add(movement.get(inward ? "pallet_id" : "brand"));
                headers.add(movement.get(inward ? "warehouse_name" : "capacity"));
                headers.add(movement.get("remarks"));
                if (inward) {
                    Object type = headers.get(3);
                    Object classification = headers.get(6);
                    if ("INVERTER".equals(type)) headers.set(6, "INVERTER");
                    else if ("NON_DCR".equals(classification)) headers.set(6, "NON-DCR");
                    headers.add(movement.get("vehicle_no"));
                } else {
                    headers.add(movement.get("location"));
                }
            }
            for (int r=2; r<=totalRow+serials.size(); r++) {
                if (r>sheetRows.size()) {
                    Element next=(Element)lastTemplate.cloneNode(false);
                    next.setAttribute("r",Integer.toString(r));
                    Element label=(Element)lastTemplate.getElementsByTagNameNS(XML,"c").item(0).cloneNode(false);
                    label.setAttribute("r","A"+r);
                    inline(sheet,label,"Serial No. "+(r-totalRow));
                    next.appendChild(label);
                    data.appendChild(next);
                    sheetRows.add(next);
                }
                Element row=sheetRows.get(r-1);
                Element cell=null;
                if (r<=templateRows && i<14) {
                    NodeList existing=row.getElementsByTagNameNS(XML,"c");
                    cell=(Element)existing.item(i+1);
                }
                if (cell==null) {
                    cell=(Element)columnStyles.get(Math.min(r,templateRows)-1).cloneNode(false);
                    cell.setAttribute("r",col+r);
                    row.appendChild(cell);
                }
                while (cell.hasChildNodes()) cell.removeChild(cell.getFirstChild());
                cell.removeAttribute("t");
                if (r==totalRow) {
                    Element formula=sheet.createElementNS(XML,"f");
                    formula.setTextContent("COUNTA("+col+(totalRow+1)+":"+col+Math.max(templateRows,totalRow+serials.size())+")");
                    cell.appendChild(formula);
                    Element total=sheet.createElementNS(XML,"v");
                    total.setTextContent(Integer.toString(serials.size()));
                    cell.appendChild(total);
                } else if (movement!=null) {
                    Object value=r<totalRow ? headers.get(r-2) : serials.get(r-totalRow-1);
                    if (r==2) {
                        cell.setAttribute("s","40");
                        Element date=sheet.createElementNS(XML,"v");
                        date.setTextContent(value.toString());
                        cell.appendChild(date);
                    } else if (value!=null) inline(sheet,cell,value.toString());
                }
            }
        }
        first(sheet,"dimension").setAttribute("ref","A1:"+lastColumn+sheetRows.size());
    }

    private static void label(Document sheet, Element row, String value) {
        Element cell = (Element)row.getElementsByTagNameNS(XML,"c").item(0);
        while (cell.hasChildNodes()) cell.removeChild(cell.getFirstChild());
        inline(sheet, cell, value);
    }

    private static String columnName(int index) {
        StringBuilder name=new StringBuilder();
        for (int value=index+1; value>0; value=(value-1)/26)
            name.append((char)('A'+(value-1)%26));
        return name.reverse().toString();
    }
    private static String formatDate(String date) throws Exception {
        if (date == null || !date.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}")) {
            throw new IOException("Stock movement does not have a valid date.");
        }
        SimpleDateFormat reader = new SimpleDateFormat("yyyy-MM-dd", Locale.ROOT);
        TimeZone utc = TimeZone.getTimeZone("UTC");
        reader.setTimeZone(utc);
        reader.setLenient(false);
        return Long.toString(reader.parse(date).getTime() / 86400000L + 25569L);
    }

    private static void inline(Document doc, Element cell, String value) {
        Element data = doc.createElementNS(XML, "is");
        Element text = doc.createElementNS(XML, "t");
        text.setAttributeNS("http://www.w3.org/XML/1998/namespace", "xml:space", "preserve");
        text.setTextContent(value);
        data.appendChild(text);
        cell.setAttribute("t", "inlineStr");
        cell.appendChild(data);
    }

    private static Element first(Document doc, String localName) throws IOException {
        Node node = doc.getElementsByTagNameNS(XML, localName).item(0);
        if (node instanceof Element) return (Element) node;
        throw new IOException("Missing workbook element: " + localName);
    }

    private static Element child(Element parent, String localName) {
        for (Node node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
            if (node instanceof Element && localName.equals(node.getLocalName())) return (Element) node;
        }
        return null;
    }

    private static Document parse(byte[] bytes) throws Exception {
        if (bytes == null) {
            throw new IOException("Missing workbook XML.");
        }
        String xml = new String(bytes, StandardCharsets.UTF_8);
        if (xml.contains("<!DOCTYPE")) {
            throw new IOException("Invalid workbook XML.");
        }
        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        factory.setNamespaceAware(true);
        javax.xml.parsers.DocumentBuilder builder = factory.newDocumentBuilder();
        builder.setEntityResolver((publicId, systemId) -> {
            throw new org.xml.sax.SAXException("External workbook XML entities are disabled.");
        });
        Document document = builder.parse(new org.xml.sax.InputSource(new java.io.StringReader(xml)));
        if (document.getDoctype() != null) {
            throw new IOException("Workbook XML must not declare a document type.");
        }
        return document;
    }

    private static byte[] serialize(Document document) throws Exception {
        ByteArrayOutputStream result = new ByteArrayOutputStream();
        TransformerFactory factory = TransformerFactory.newInstance();
        factory.setURIResolver((href, base) -> {
            throw new javax.xml.transform.TransformerException("External workbook XML resources are disabled.");
        });
        factory.newTransformer().transform(new DOMSource(document), new StreamResult(result));
        return excelSafeXml(new String(result.toByteArray(), StandardCharsets.UTF_8))
            .getBytes(StandardCharsets.UTF_8);
    }

    static String excelSafeXml(String xml) throws IOException {
        Matcher references = CHARACTER_REFERENCE.matcher(xml);
        StringBuilder fixed = new StringBuilder(xml.length());
        int cursor = 0;
        while (references.find()) {
            int start = references.start();
            int codePoint = referenceValue(references.group(1));
            if (codePoint >= 0xd800 && codePoint <= 0xdbff) {
                int next = references.end();
                if (!references.find() || references.start() != next) {
                    throw new IOException("Invalid Unicode in workbook.");
                }
                int low = referenceValue(references.group(1));
                if (low < 0xdc00 || low > 0xdfff) throw new IOException("Invalid Unicode in workbook.");
                fixed.append(xml, cursor, start)
                    .append("&#").append(Character.toCodePoint((char) codePoint, (char) low)).append(';');
                cursor = references.end();
            } else if (!validXmlCharacter(codePoint)) {
                throw new IOException("Invalid character in workbook.");
            }
        }
        fixed.append(xml, cursor, xml.length());
        for (int i = 0; i < fixed.length();) {
            int codePoint = fixed.codePointAt(i);
            if (!validXmlCharacter(codePoint)) throw new IOException("Invalid character in workbook.");
            i += Character.charCount(codePoint);
        }
        return fixed.toString();
    }

    private static int referenceValue(String value) throws IOException {
        try {
            return value.startsWith("x") ? Integer.parseInt(value.substring(1), 16) : Integer.parseInt(value);
        } catch (NumberFormatException error) {
            throw new IOException("Invalid character reference in workbook.", error);
        }
    }

    private static boolean validXmlCharacter(int value) {
        return value == 9 || value == 10 || value == 13 || (value >= 0x20 && value <= 0xd7ff)
            || (value >= 0xe000 && value <= 0xfffd) || (value >= 0x10000 && value <= 0x10ffff);
    }
}
