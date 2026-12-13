// Run via File > Scripts > Browse. Only the generated test document is closed.
(function () {
    var dialogs = app.displayDialogs;
    var dir = new Folder(Folder.temp + "/pscl-" + new Date().getTime());
    var doc, result;
    try {
        app.displayDialogs = DialogModes.NO;
        if (dir.exists || !dir.create()) throw Error("Cannot create test directory");
        var psd = new File(dir + "/layers.psd");
        var png = new File(dir + "/export.png");
        doc = app.documents.add(UnitValue(64, "px"), UnitValue(64, "px"), 72,
                                "PSCL test", NewDocumentMode.RGB, DocumentFill.WHITE);
        var layer = doc.artLayers.add();
        layer.name = "Paint";
        var color = new SolidColor();
        color.rgb.hexValue = "336699";
        doc.selection.selectAll();
        doc.selection.fill(color);
        doc.selection.deselect();
        doc.saveAs(psd, new PhotoshopSaveOptions());
        doc.close(SaveOptions.DONOTSAVECHANGES);
        doc = app.open(psd);
        if (doc.layers.length !== 2 || doc.layers[0].name !== "Paint")
            throw Error("PSD layer check failed");
        doc.saveAs(png, new PNGSaveOptions(), true);
        if (!png.exists || !png.length) throw Error("PNG export failed");
        result = "PASS";
    } catch (e) {
        result = "FAIL at line " + e.line + " - " + e.message;
    } finally {
        app.displayDialogs = dialogs;
        if (doc) doc.close(SaveOptions.DONOTSAVECHANGES);
    }
    alert("Photoshop " + app.version + " " + result + "\n" + dir.fsName);
}());
