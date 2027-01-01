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
        return populate(template, inward, outward, warehouse, new ArrayList<>(), new ArrayList<>());
    }

    static byte[] populate(byte[] template, List<?> inward, List<?> outward, String warehouse, List<?> returns) throws Exception {
        return populate(template, inward, outward, warehouse, returns, new ArrayList<>());
    }

    static byte[] populate(byte[] template, List<?> inward, List<?> outward, String warehouse, List<?> returns, List<?> damaged) throws Exception {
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

        // Always append dedicated RETURNS and DAMAGED sheets matching INWARD/OUTWARD layout.
        List<String> sheetNames = new ArrayList<>();
        sheetNames.add("INWARD");
        sheetNames.add("OUTWARD");
        addEventSheet(
            parts,
            "xl/worksheets/sheet3.xml",
            "3",
            "rId8",
            "RETURNS",
            "SUNVINE RETURNS STOCK DATA",
            "Return Date",
            returns != null ? returns : new ArrayList<>()
        );
        sheetNames.add("RETURNS");
        addEventSheet(
            parts,
            "xl/worksheets/sheet4.xml",
            "4",
            "rId9",
            "DAMAGED",
            "SUNVINE DAMAGED STOCK DATA",
            "Damaged Date",
            damaged != null ? damaged : new ArrayList<>()
        );
        sheetNames.add("DAMAGED");
        updateAppXmlSheets(parts, sheetNames);

        // Drop stale calcChain.xml: row insertion shifts formula rows (e.g. row 12 -> 13),
        // and Excel rebuilds calcChain cleanly on open without a repair warning.
        dropStaleCalcChain(parts);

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
                        cell.setAttribute("s","21");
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
        return filterIgnorablePrefixes(fixed.toString());
    }

    /**
     * Android's DOM serializer may rename or drop unused namespace prefixes
     * (e.g. xr -> ns2, dropping xr2/xr3) while keeping mc:Ignorable intact,
     * which causes Microsoft Excel to reject sheet1.xml/sheet2.xml (0x808c0002).
     */
    private static String filterIgnorablePrefixes(String xml) {
        int ignorableIdx = xml.indexOf("mc:Ignorable=\"");
        if (ignorableIdx < 0) return xml;
        int valueStart = ignorableIdx + "mc:Ignorable=\"".length();
        int valueEnd = xml.indexOf('"', valueStart);
        if (valueEnd < 0) return xml;
        int tagEnd = xml.indexOf('>', ignorableIdx);
        if (tagEnd < 0) return xml;
        int tagStart = xml.lastIndexOf('<', ignorableIdx);
        if (tagStart < 0) return xml;

        String openTag = xml.substring(tagStart, tagEnd + 1);
        java.util.Set<String> declared = new java.util.HashSet<>();
        Matcher nsMatcher = Pattern.compile("xmlns:([A-Za-z_][\\w.-]*)\\s*=").matcher(openTag);
        while (nsMatcher.find()) declared.add(nsMatcher.group(1));

        String rawPrefixes = xml.substring(valueStart, valueEnd).trim();
        StringBuilder kept = new StringBuilder();
        for (String prefix : rawPrefixes.split("\\s+")) {
            if (!prefix.isEmpty() && declared.contains(prefix)) {
                if (kept.length() > 0) kept.append(' ');
                kept.append(prefix);
            }
        }

        if (kept.length() == 0) {
            int removeStart = (ignorableIdx > 0 && xml.charAt(ignorableIdx - 1) == ' ')
                ? ignorableIdx - 1
                : ignorableIdx;
            return xml.substring(0, removeStart) + xml.substring(valueEnd + 1);
        }
        return xml.substring(0, valueStart) + kept + xml.substring(valueEnd);
    }

    private static int referenceValue(String value) throws IOException {
        try {
            return value.startsWith("x") ? Integer.parseInt(value.substring(1), 16) : Integer.parseInt(value);
        } catch (NumberFormatException error) {
            throw new IOException("Invalid character reference in workbook.", error);
        }
    }

    private static void addEventSheet(
        Map<String, byte[]> parts,
        String sheetPath,
        String sheetId,
        String relId,
        String sheetName,
        String bannerTitle,
        String dateLabel,
        List<?> rows
    ) throws Exception {
        final String relNs = "http://schemas.openxmlformats.org/package/2006/relationships";
        final String officeRelNs = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
        final String ctNs = "http://schemas.openxmlformats.org/package/2006/content-types";
        final String target = sheetPath.startsWith("xl/") ? sheetPath.substring(3) : sheetPath;

        // Group events into vertical columns matching INWARD / OUTWARD format.
        Map<String, List<Map<?, ?>>> grouped = new LinkedHashMap<>();
        for (Object raw : rows) {
            if (!(raw instanceof Map)) continue;
            Map<?, ?> m = (Map<?, ?>) raw;
            String key = String.join("\u001F",
                safeStr(m.get("date")),
                safeStr(m.get("outward_party")),
                safeStr(m.get("outward_challan")),
                safeStr(m.get("item_type")),
                safeStr(m.get("brand")),
                safeStr(m.get("capacity")),
                safeStr(m.get("dcr_type")),
                safeStr(m.get("from_status")),
                safeStr(m.get("to_status")),
                safeStr(m.get("remarks"))
            );
            grouped.computeIfAbsent(key, ignored -> new ArrayList<>()).add(m);
        }

        List<List<Map<?, ?>>> groups = new ArrayList<>(grouped.values());
        int maxSerials = 0;
        for (List<Map<?, ?>> g : groups) {
            if (g.size() > maxSerials) maxSerials = g.size();
        }
        int totalRow = 13;
        int lastRow = Math.max(totalRow + 1, totalRow + maxSerials);
        int dataCols = Math.max(7, groups.size());
        int lastColIndex = dataCols; // Col A = 0, data cols = 1..dataCols
        String lastColName = columnName(lastColIndex);

        String[] rowLabels = new String[] {
            dateLabel,
            "Outward Party",
            "Outward Challan",
            "Outward Date",
            "Item Type",
            "Brand",
            "Wattage / Cap.",
            "DCR Type",
            "From -> To Status",
            "Current Status",
            "Remarks"
        };

        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        factory.setNamespaceAware(true);
        Document sheet = factory.newDocumentBuilder().newDocument();
        Element worksheet = sheet.createElementNS(XML, "worksheet");
        sheet.appendChild(worksheet);

        Element dimension = sheet.createElementNS(XML, "dimension");
        dimension.setAttribute("ref", "A1:" + lastColName + lastRow);
        worksheet.appendChild(dimension);

        Element sheetViews = sheet.createElementNS(XML, "sheetViews");
        Element sheetView = sheet.createElementNS(XML, "sheetView");
        sheetView.setAttribute("workbookViewId", "0");
        Element pane = sheet.createElementNS(XML, "pane");
        pane.setAttribute("xSplit", "1");
        pane.setAttribute("ySplit", "12");
        pane.setAttribute("topLeftCell", "B13");
        pane.setAttribute("activePane", "bottomRight");
        pane.setAttribute("state", "frozen");
        sheetView.appendChild(pane);
        sheetViews.appendChild(sheetView);
        worksheet.appendChild(sheetViews);

        Element cols = sheet.createElementNS(XML, "cols");
        Element colA = sheet.createElementNS(XML, "col");
        colA.setAttribute("min", "1");
        colA.setAttribute("max", "1");
        colA.setAttribute("width", "26");
        colA.setAttribute("customWidth", "1");
        cols.appendChild(colA);
        Element colData = sheet.createElementNS(XML, "col");
        colData.setAttribute("min", "2");
        colData.setAttribute("max", Integer.toString(lastColIndex + 1));
        colData.setAttribute("width", "24");
        colData.setAttribute("customWidth", "1");
        cols.appendChild(colData);
        worksheet.appendChild(cols);

        Element sheetData = sheet.createElementNS(XML, "sheetData");
        worksheet.appendChild(sheetData);

        // Row 1: Green banner title matching INWARD / OUTWARD
        Element titleRow = sheet.createElementNS(XML, "row");
        titleRow.setAttribute("r", "1");
        titleRow.setAttribute("ht", "24");
        titleRow.setAttribute("customHeight", "1");
        for (int c = 0; c <= lastColIndex; c++) {
            appendInlineStringCell(
                sheet,
                titleRow,
                columnName(c) + "1",
                c == 0 ? bannerTitle : "",
                c == 0 ? "1" : "2"
            );
        }
        sheetData.appendChild(titleRow);

        // Rows 2..12: Metadata labels (col A) + values (cols B..)
        for (int r = 2; r <= 12; r++) {
            Element row = sheet.createElementNS(XML, "row");
            row.setAttribute("r", Integer.toString(r));
            row.setAttribute("ht", "20");
            row.setAttribute("customHeight", "1");
            appendInlineStringCell(
                sheet,
                row,
                "A" + r,
                rowLabels[r - 2],
                r == 2 ? "12" : "13"
            );
            for (int c = 0; c < dataCols; c++) {
                String ref = columnName(c + 1) + r;
                if (c < groups.size()) {
                    Map<?, ?> first = groups.get(c).get(0);
                    if (r == 2) {
                        String rawDate = safeStr(first.get("date"));
                        if (rawDate.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}")) {
                            Element cell = sheet.createElementNS(XML, "c");
                            cell.setAttribute("r", ref);
                            cell.setAttribute("s", "21");
                            Element v = sheet.createElementNS(XML, "v");
                            v.setTextContent(formatDate(rawDate));
                            cell.appendChild(v);
                            row.appendChild(cell);
                        } else {
                            appendInlineStringCell(sheet, row, ref, rawDate, "3");
                        }
                    } else {
                        String val = switch (r) {
                            case 3 -> safeStr(first.get("outward_party"));
                            case 4 -> safeStr(first.get("outward_challan"));
                            case 5 -> safeStr(first.get("outward_date"));
                            case 6 -> safeStr(first.get("item_type"));
                            case 7 -> safeStr(first.get("brand"));
                            case 8 -> safeStr(first.get("capacity"));
                            case 9 -> safeStr(first.get("dcr_type"));
                            case 10 -> safeStr(first.get("from_status")) + " -> " + safeStr(first.get("to_status"));
                            case 11 -> safeStr(first.get("current_status"));
                            case 12 -> safeStr(first.get("remarks"));
                            default -> "";
                        };
                        appendInlineStringCell(sheet, row, ref, val, "6");
                    }
                } else {
                    Element empty = sheet.createElementNS(XML, "c");
                    empty.setAttribute("r", ref);
                    empty.setAttribute("s", r == 2 ? "21" : "6");
                    row.appendChild(empty);
                }
            }
            sheetData.appendChild(row);
        }

        // Row 13: Total row with COUNTA formulas matching INWARD / OUTWARD
        Element totalRowEl = sheet.createElementNS(XML, "row");
        totalRowEl.setAttribute("r", Integer.toString(totalRow));
        totalRowEl.setAttribute("ht", "22");
        totalRowEl.setAttribute("customHeight", "1");
        appendInlineStringCell(sheet, totalRowEl, "A" + totalRow, "Total Units", "7");
        for (int c = 0; c < dataCols; c++) {
            String col = columnName(c + 1);
            Element cell = sheet.createElementNS(XML, "c");
            cell.setAttribute("r", col + totalRow);
            cell.setAttribute("s", "8");
            Element formula = sheet.createElementNS(XML, "f");
            formula.setTextContent("COUNTA(" + col + (totalRow + 1) + ":" + col + lastRow + ")");
            cell.appendChild(formula);
            Element v = sheet.createElementNS(XML, "v");
            v.setTextContent(Integer.toString(c < groups.size() ? groups.get(c).size() : 0));
            cell.appendChild(v);
            totalRowEl.appendChild(cell);
        }
        sheetData.appendChild(totalRowEl);

        // Rows 14+: Serial rows (text format s="18" to preserve leading zeros)
        for (int sIdx = 0; sIdx < (lastRow - totalRow); sIdx++) {
            int r = totalRow + 1 + sIdx;
            Element row = sheet.createElementNS(XML, "row");
            row.setAttribute("r", Integer.toString(r));
            row.setAttribute("ht", "20");
            row.setAttribute("customHeight", "1");
            appendInlineStringCell(
                sheet,
                row,
                "A" + r,
                sIdx == 0 ? "Serial No." : "",
                "9"
            );
            for (int c = 0; c < dataCols; c++) {
                String ref = columnName(c + 1) + r;
                if (c < groups.size() && sIdx < groups.get(c).size()) {
                    String serial = safeStr(groups.get(c).get(sIdx).get("serial_raw"));
                    appendInlineStringCell(sheet, row, ref, serial, "18");
                } else {
                    Element empty = sheet.createElementNS(XML, "c");
                    empty.setAttribute("r", ref);
                    empty.setAttribute("s", "18");
                    row.appendChild(empty);
                }
            }
            sheetData.appendChild(row);
        }

        // Merge title banner across A1:<lastCol>1
        Element mergeCells = sheet.createElementNS(XML, "mergeCells");
        mergeCells.setAttribute("count", "1");
        Element mergeCell = sheet.createElementNS(XML, "mergeCell");
        mergeCell.setAttribute("ref", "A1:" + lastColName + "1");
        mergeCells.appendChild(mergeCell);
        worksheet.appendChild(mergeCells);

        parts.put(sheetPath, serialize(sheet));

        // Register sheet in xl/workbook.xml
        Document workbook = parse(parts.get("xl/workbook.xml"));
        Element sheetsEl = first(workbook, "sheets");
        Element newSheet = workbook.createElementNS(XML, "sheet");
        newSheet.setAttribute("name", sheetName);
        newSheet.setAttribute("sheetId", sheetId);
        newSheet.setAttributeNS(officeRelNs, "r:id", relId);
        sheetsEl.appendChild(newSheet);
        parts.put("xl/workbook.xml", serialize(workbook));

        // Register relationship in xl/_rels/workbook.xml.rels
        Document rels = parse(parts.get("xl/_rels/workbook.xml.rels"));
        Element relsRoot = rels.getDocumentElement();
        Element newRel = rels.createElementNS(relNs, "Relationship");
        newRel.setAttribute("Id", relId);
        newRel.setAttribute("Type", officeRelNs + "/worksheet");
        newRel.setAttribute("Target", target);
        relsRoot.appendChild(newRel);
        parts.put("xl/_rels/workbook.xml.rels", serialize(rels));

        // Register content type in [Content_Types].xml
        Document types = parse(parts.get("[Content_Types].xml"));
        Element typesRoot = types.getDocumentElement();
        Element override = types.createElementNS(ctNs, "Override");
        override.setAttribute("PartName", "/" + sheetPath);
        override.setAttribute("ContentType", "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml");
        typesRoot.appendChild(override);
        parts.put("[Content_Types].xml", serialize(types));
    }

    private static String safeStr(Object val) {
        return val == null ? "" : String.valueOf(val);
    }

    private static void updateAppXmlSheets(Map<String, byte[]> parts, List<String> sheetNames) {
        byte[] appBytes = parts.get("docProps/app.xml");
        if (appBytes == null) return;
        String appXml = new String(appBytes, StandardCharsets.UTF_8);
        appXml = appXml.replace("<vt:i4>2</vt:i4>", "<vt:i4>" + sheetNames.size() + "</vt:i4>");
        StringBuilder vector = new StringBuilder();
        vector.append("<vt:vector size=\"").append(sheetNames.size()).append("\" baseType=\"lpstr\">");
        for (String name : sheetNames) {
            vector.append("<vt:lpstr>").append(name).append("</vt:lpstr>");
        }
        vector.append("</vt:vector>");
        appXml = appXml.replace(
            "<vt:vector size=\"2\" baseType=\"lpstr\"><vt:lpstr>INWARD</vt:lpstr><vt:lpstr>OUTWARD</vt:lpstr></vt:vector>",
            vector.toString()
        );
        parts.put("docProps/app.xml", appXml.getBytes(StandardCharsets.UTF_8));
    }

    private static void dropStaleCalcChain(Map<String, byte[]> parts) throws Exception {
        parts.remove("xl/calcChain.xml");
        byte[] relsBytes = parts.get("xl/_rels/workbook.xml.rels");
        if (relsBytes != null) {
            Document rels = parse(relsBytes);
            NodeList list = rels.getElementsByTagName("Relationship");
            for (int i = list.getLength() - 1; i >= 0; i--) {
                Element el = (Element) list.item(i);
                if ("calcChain.xml".equals(el.getAttribute("Target"))) {
                    el.getParentNode().removeChild(el);
                }
            }
            parts.put("xl/_rels/workbook.xml.rels", serialize(rels));
        }
        byte[] typesBytes = parts.get("[Content_Types].xml");
        if (typesBytes != null) {
            Document types = parse(typesBytes);
            NodeList list = types.getElementsByTagName("Override");
            for (int i = list.getLength() - 1; i >= 0; i--) {
                Element el = (Element) list.item(i);
                if ("/xl/calcChain.xml".equals(el.getAttribute("PartName"))) {
                    el.getParentNode().removeChild(el);
                }
            }
            parts.put("[Content_Types].xml", serialize(types));
        }
    }

    private static void appendInlineStringCell(Document doc, Element row, String ref, String value, String style) {
        Element cell = doc.createElementNS(XML, "c");
        cell.setAttribute("r", ref);
        if (style != null) {
            cell.setAttribute("s", style);
        }
        cell.setAttribute("t", "inlineStr");
        Element is = doc.createElementNS(XML, "is");
        Element t = doc.createElementNS(XML, "t");
        if (value.startsWith(" ") || value.endsWith(" ")) {
            t.setAttribute("xml:space", "preserve");
        }
        t.setTextContent(value);
        is.appendChild(t);
        cell.appendChild(is);
        row.appendChild(cell);
    }

    private static boolean validXmlCharacter(int value) {
        return value == 9 || value == 10 || value == 13 || (value >= 0x20 && value <= 0xd7ff)
            || (value >= 0xe000 && value <= 0xfffd) || (value >= 0x10000 && value <= 0x10ffff);
    }
}
