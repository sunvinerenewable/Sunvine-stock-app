package com.sunvine.scanner;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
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
    private static final String HASH = "d9911db94a0a5f627e39316b6b3f21863cfcef4b9ff3d7b17feb660c5b586ffb";
    private static final String XML = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
    private static final int MAX_BATCHES = 14;
    private static final int MAX_SERIALS = 85;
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
            first(workbook, "workbookView").setAttribute("activeTab", "2");
            parts.put(name, serialize(workbook));
        }
        for (int i = 2; i <= 3; i++) {
            String name = "xl/worksheets/sheet" + i + ".xml";
            Document sheet = parse(parts.get(name));
            if (i == 2) populateMovements(sheet, inward, true, warehouse);
            if (i == 3) populateMovements(sheet, outward, false, warehouse);
            if (outwardFirst) {
                Element view = first(sheet, "sheetView");
                if (i == 2) view.removeAttribute("tabSelected");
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
        if (movements.size() > MAX_BATCHES) {
            throw new IllegalArgumentException("The template fits 14 batches per sheet. Select a narrower date range.");
        }
        List<List<?>> rows = new ArrayList<>();
        List<List<?>> allSerials = new ArrayList<>();
        for (Object item : movements) {
            Map<?, ?> movement = (Map<?, ?>) item;
            List<?> source = (List<?>) movement.get("metadata");
            List<?> serials = (List<?>) movement.get("serials");
            if (serials.size() > MAX_SERIALS) {
                throw new IllegalArgumentException("A batch exceeds the template limit of 85 serials.");
            }
            allSerials.add(serials);
            String date = formatDate((String) movement.get("date"));
            List<Object> values = new ArrayList<>();
            values.add(date);
            for (int i = 0; i < 6; i++) values.add(source.get(i));
            if (inward) {
                values.add(movement.get("pallet_id"));
                values.add(movement.get("warehouse_name") != null ? movement.get("warehouse_name") : warehouse);
                values.add(movement.get("remarks"));
            } else {
                values.add(movement.get("brand"));
                values.add(movement.get("capacity"));
                values.add(movement.get("remarks"));
            }
            rows.add(values);
        }
        Set<String> filled = new HashSet<>();
        for (Element cell : cells(sheet)) {
            String address = cell.getAttribute("r");
            if (!address.matches("[B-O][0-9]+")) continue;
            int index = address.charAt(0) - 'B';
            int row = Integer.parseInt(address.substring(1));
            if (row < 2 || row > 97) continue;
            Element cached = child(cell, "v");
            if (row == 12) {
                if (child(cell, "f") == null || cached == null) throw new IOException("Template total formula missing.");
                cached.setTextContent(Integer.toString(index < movements.size() ? allSerials.get(index).size() : 0));
                continue;
            }
            if (child(cell, "f") != null) throw new IOException("Unexpected template formula in data area.");
            if (cached != null) cell.removeChild(cached);
            Element oldString = child(cell, "is");
            if (oldString != null) cell.removeChild(oldString);
            cell.removeAttribute("t");
            if (index >= rows.size()) continue;
            Object value = row <= 11 ? rows.get(index).get(row - 2)
                : row - 13 < allSerials.get(index).size() ? allSerials.get(index).get(row - 13) : null;
            if (value != null) {
                inline(sheet, cell, value.toString());
                filled.add(address);
            }
        }
        for (int i = 0; i < rows.size(); i++) {
            String column = Character.toString((char) ('B' + i));
            for (int j = 0; j < allSerials.get(i).size(); j++) {
                if (!filled.contains(column + (j + 13))) throw new IOException("Template serial cell is missing.");
            }
            for (int j = 0; j < rows.get(i).size(); j++) {
                if (rows.get(i).get(j) != null && !filled.contains(column + (j + 2))) {
                    throw new IOException("Template metadata cell is missing.");
                }
            }
        }
    }

    private static String formatDate(String date) throws Exception {
        if (date == null || !date.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}")) {
            throw new IOException("Stock movement does not have a valid date.");
        }
        SimpleDateFormat reader = new SimpleDateFormat("yyyy-MM-dd", Locale.ROOT);
        SimpleDateFormat writer = new SimpleDateFormat("dd-MMM-yyyy", Locale.ENGLISH);
        TimeZone utc = TimeZone.getTimeZone("UTC");
        reader.setTimeZone(utc);
        writer.setTimeZone(utc);
        reader.setLenient(false);
        return writer.format(reader.parse(date));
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

    private static List<Element> cells(Document doc) {
        NodeList nodes = doc.getElementsByTagNameNS(XML, "c");
        List<Element> result = new ArrayList<>();
        for (int i = 0; i < nodes.getLength(); i++) result.add((Element) nodes.item(i));
        return result;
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
        if (bytes == null || new String(bytes, StandardCharsets.UTF_8).contains("<!DOCTYPE")) {
            throw new IOException("Invalid workbook XML.");
        }
        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        factory.setNamespaceAware(true);
        return factory.newDocumentBuilder().parse(new ByteArrayInputStream(bytes));
    }

    private static byte[] serialize(Document document) throws Exception {
        ByteArrayOutputStream result = new ByteArrayOutputStream();
        TransformerFactory.newInstance().newTransformer().transform(new DOMSource(document), new StreamResult(result));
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
