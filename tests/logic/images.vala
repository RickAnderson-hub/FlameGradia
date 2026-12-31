namespace Gd.Tests {
    private PixelBuffer pixels_of (int width, int height, owned PixelFunc color) {
        return new PixelBuffer (texture_of (width, height, (owned) color));
    }

    private void test_padding_analysis () {
        // A black box with uneven white margins: 10 left, 20 right, 5 above and 15 below
        var balance = pixels_of (100, 60, (x, y) => x >= 10 && x < 80 && y >= 5 && y < 45 ? BLACK : WHITE).analyze ().balance;
        assert_cmpint (balance.left, CompareOperator.EQ, 10);
        assert_cmpint (balance.right, CompareOperator.EQ, 0);
        assert_cmpint (balance.top, CompareOperator.EQ, 15);
        assert_cmpint (balance.bottom, CompareOperator.EQ, 5);
        assert_true (balance.color.equal ({ 1, 1, 1, 1 }));
        // There is no color to extend a transparent margin with
        assert_cmpfloat (pixels_of (20, 20, (x, y) => x == 9 ? BLACK : 0).analyze_padding ().color.alpha, CompareOperator.EQ, 0);
    }

    private void test_content_analysis () {
        // A window screenshot: opaque in the middle, with a cut corner and a transparent edge
        var analysis = pixels_of (100, 100, (x, y) => x >= 10 && x < 90 && y >= 20 && y < 80 && x + y > 34 ? BLUE : 0).analyze ();
        same_rect (analysis.content, 0.1f, 0.2f, 0.8f, 0.6f);
        assert_cmpfloat (analysis.content_radius, CompareOperator.GT, 0);
        same_rect (pixels_of (10, 10, (x, y) => 0).analyze ().content, 0, 0, 1, 1);
    }

    private void test_crop () {
        var texture = texture_of (20, 10, (x, y) => (uint32) x << 24 | (uint32) y << 16 | 0xff);
        var cropped = ImageIO.crop (texture, 5, 3, 4, 2);
        assert_cmpint (cropped.width, CompareOperator.EQ, 4);
        assert_cmpint (cropped.height, CompareOperator.EQ, 2);
        assert_cmphex (pixel (cropped, 0, 0), CompareOperator.EQ, 0x050300ffu);
        assert_cmphex (pixel (cropped, 3, 1), CompareOperator.EQ, 0x080400ffu);
        var copy = new PixelBuffer.from_data (4, 2, 16, new PixelBuffer (cropped).bytes).to_texture ();
        assert_cmphex (pixel (copy, 3, 1), CompareOperator.EQ, 0x080400ffu);
    }

    // Upright strokes that look like letters to the line finder
    private bool letters (int x, int y, int top, int height) {
        return x >= 20 && x < 200 && y >= top && y < top + height && x % 6 < 2;
    }

    private void test_text_line () {
        float top, bottom;
        var page = pixels_of (240, 120, (x, y) => letters (x, y, 30, 12) || letters (x, y, 60, 12) ? BLACK : WHITE);
        assert_true (TextLineFinder.find (page, 100, 35, 1, out top, out bottom));
        assert_true (top >= 27 && top <= 30 && bottom >= 42 && bottom <= 45);
        // The second line is not mixed up with the first
        assert_true (TextLineFinder.find (page, 100, 70, 1, out top, out bottom));
        assert_true (top >= 57 && top <= 60 && bottom >= 72 && bottom <= 75);
        // Just above the letters still counts, far away does not
        assert_true (TextLineFinder.find (page, 100, 26, 1, out top, out bottom));
        assert_false (TextLineFinder.find (page, 100, 100, 1, out top, out bottom));
        assert_false (TextLineFinder.find (page, -1, 5, 1, out top, out bottom));
        assert_false (TextLineFinder.find (page, 5, 120, 1, out top, out bottom));
    }

    private void test_text_line_details () {
        float top, bottom;
        // Lines that touch, as with descenders, are split where few strokes are left
        var merged = pixels_of (240, 120, (x, y) => letters (x, y, 30, 14) || letters (x, y, 46, 14) || (x == 50 && y >= 30 && y < 60) ? BLACK : WHITE);
        assert_true (TextLineFinder.find (merged, 100, 36, 1, out top, out bottom));
        assert_true (bottom < 50);
        assert_true (TextLineFinder.find (merged, 100, 54, 1, out top, out bottom));
        assert_true (top > 40);
        // Dots above the letters belong to the line
        var dotted = pixels_of (240, 120, (x, y) => letters (x, y, 40, 12) || (y >= 35 && y < 38 && x % 60 < 3) ? BLACK : WHITE);
        assert_true (TextLineFinder.find (dotted, 100, 45, 1, out top, out bottom));
        assert_true (top <= 35);
        // A box around the text is not part of it
        var framed = pixels_of (240, 120, (x, y) => letters (x, y, 40, 12) || y == 34 || y == 58 || x == 10 || x == 220 ? BLACK : WHITE);
        assert_true (TextLineFinder.find (framed, 100, 45, 1, out top, out bottom));
        assert_true (top > 34 && bottom < 58);
        // A photo has no plain background to read text from
        var noise = pixels_of (240, 120, (x, y) => (uint32) (x * 7919 + y * 104729) << 8 | 0xff);
        assert_false (TextLineFinder.find (noise, 100, 45, 1, out top, out bottom));
    }

    private void test_host_path () {
        assert_true (LoadedImage.resolve_host_path ("/some/file.png") == "/some/file.png");
    }

    private void test_ocr_models () {
        var ocr = OCR.get_default ();
        assert_true (ocr.find ("eng") != null);
        assert_true (ocr.find ("klingon") == null);
        for (var i = 1; i < ocr.models.length; i++)
            assert_true (strcmp (ocr.models[i - 1].name, ocr.models[i].name) <= 0);
    }

    // Says https://example.com
    private const string[] QR_CODE = {
        "#######.#..##.#...#######",
        "#.....#..##.....#.#.....#",
        "#.###.#...#.###.#.#.###.#",
        "#.###.#.....##..#.#.###.#",
        "#.###.#..#.#.##.#.#.###.#",
        "#.....#...#.#.#.#.#.....#",
        "#######.#.#.#.#.#.#######",
        "........#.##.#.##........",
        "##.##.#..###.#..#.#.....#",
        "#...#..###..######.#####.",
        "#..#.##...##.#.###.###..#",
        ".##.#....#####...###.####",
        "###..#####.###.##.##....#",
        "#.#..........####...#..#.",
        "##.#.##....###.##.#.#####",
        "#.###..#...#.....###.##.#",
        "#.#.#.##..#...#.#####.##.",
        "........#.#####.#...#.##.",
        "#######....#....#.#.#...#",
        "#.....#..##.#.###...#..#.",
        "#.###.#.##..#########...#",
        "#.###.#.#.#...#.###....##",
        "#.###.#..#..#.##.#..#####",
        "#.....#.###...##...##.###",
        "#######.#.#..##.#.#..#..#"
    };

    // With the empty border that a code needs around it
    private Gdk.Texture picture_of_code () {
        return texture_of (330, 330, (x, y) => {
            int column = x / 10 - 4, row = y / 10 - 4;
            return column >= 0 && row >= 0 && column < 25 && row < 25 && QR_CODE[row][column] == '#' ? BLACK : WHITE;
        });
    }

    private string[] scan (Gdk.Texture image) {
        string[]? found = null;
        QrScan.run.begin (image, (obj, res) => found = QrScan.run.end (res));
        assert_true (wait_until (() => found != null));
        return found;
    }

    private void test_qr_codes () {
        if (!QrScan.AVAILABLE) {
            Test.skip ("Built without zxing-cpp");
            return;
        }
        var codes = scan (picture_of_code ());
        assert_cmpint (codes.length, CompareOperator.EQ, 1);
        assert_cmpstr (codes[0], CompareOperator.EQ, "https://example.com");
        assert_cmpint (scan (plain (330, 330)).length, CompareOperator.EQ, 0);
    }

    private void add_image_tests () {
        add ("/logic/image/padding", test_padding_analysis);
        add ("/logic/image/content", test_content_analysis);
        add ("/logic/image/crop", test_crop);
        add ("/logic/image/host-path", test_host_path);
        add ("/logic/text-line/find", test_text_line);
        add ("/logic/text-line/details", test_text_line_details);
        add ("/logic/ocr-models", test_ocr_models);
        add ("/logic/qr-codes", test_qr_codes);
    }
}
