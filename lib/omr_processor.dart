import 'dart:io';
import 'package:opencv_dart/opencv_dart.dart' as cv;
import 'package:path_provider/path_provider.dart';
import 'package:image/image.dart' as img_pkg;

class OmrResult {
  final double score;
  final int correct;
  final int totalQuestions;
  final List userAnswers;
  final List isCorrect;
  final String processedImagePath;
  final String debugDir;
  OmrResult({
    required this.score,
    required this.correct,
    required this.totalQuestions,
    required this.userAnswers,
    required this.isCorrect,
    required this.processedImagePath,
    required this.debugDir,
  });
}

const Map<int, int> kAnswerKey = {0: 1, 1: 4, 2: 0, 3: 3, 4: 1};

class OmrProcessor {
  static Future processSheet(String imagePath) async {
    print('\n' + '=' * 80);
    print('=== OMR PROCESSING START ===');
    print('=' * 80);
    print('Input image path: $imagePath');
    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final debugDir = Directory('${dir.path}/omr_debug_$ts');
    await debugDir.create(recursive: true);
    print('✅ Debug directory: ${debugDir.path}');

    // ============================================================================
    // STEP 1: LOAD IMAGE
    // ============================================================================
    print('\n' + '-' * 80);
    print('STEP 1: LOAD IMAGE');
    print('-' * 80);

    cv.Mat image = cv.imread(imagePath);
    if (image.isEmpty) {
      throw Exception('Failed to load image at $imagePath');
    }
    print('✅ Image loaded: ${image.cols}×${image.rows}');
    cv.imwrite('${debugDir.path}/01_original.jpg', image);

    // ============================================================================
    // STEP 2: GRAYSCALE & EDGE DETECTION
    // ============================================================================
    print('\n' + '-' * 80);
    print('STEP 2: GRAYSCALE & EDGE DETECTION');
    print('-' * 80);

    cv.Mat gray = cv.cvtColor(image, cv.COLOR_BGR2GRAY);
    cv.Mat blurred = cv.gaussianBlur(gray, (5, 5), 0);
    cv.Mat edged = cv.canny(blurred, 75, 200);
    print('✅ Canny edge detection complete');
    cv.imwrite('${debugDir.path}/02_canny.jpg', edged);

    // ============================================================================
    // STEP 3: DOCUMENT DETECTION
    // ============================================================================
    print('\n' + '-' * 80);
    print('STEP 3: DOCUMENT DETECTION');
    print('-' * 80);

    final (contours, _) = cv.findContours(
      edged,
      cv.RETR_EXTERNAL,
      cv.CHAIN_APPROX_SIMPLE,
    );
    print('✅ Found ${contours.length} contours');

    final int imageArea = image.cols * image.rows;
    final double minDocArea = imageArea * 0.05;

    cv.VecPoint? docCnt;
    double bestDocArea = 0;

    final sortedContours = List<cv.VecPoint>.from(contours)
      ..sort((a, b) => cv.contourArea(b).compareTo(cv.contourArea(a)));

    for (final c in sortedContours) {
      final peri = cv.arcLength(c, true);
      final approx = cv.approxPolyDP(c, 0.02 * peri, true);

      if (approx.length != 4) continue;

      final area = cv.contourArea(approx);
      if (area < minDocArea) continue;

      final rect = cv.boundingRect(approx);
      final double aspect = rect.width / rect.height.toDouble();

      if (aspect < 0.5 || aspect > 2.0) continue;

      if (area > bestDocArea) {
        bestDocArea = area;
        docCnt = approx;
      }
    }

    if (docCnt == null) {
      final h = image.rows;
      final w = image.cols;
      docCnt = cv.VecPoint.fromList([
        cv.Point(0, 0),
        cv.Point(w, 0),
        cv.Point(w, h),
        cv.Point(0, h),
      ]);
      print('⚠️  Using full image');
    } else {
      print('✅ Document contour found');
    }

    // ============================================================================
    // STEP 4: PERSPECTIVE TRANSFORM (WITH DETAILED LOGGING)
    // ============================================================================
    print('\n' + '-' * 80);
    print('STEP 4: PERSPECTIVE TRANSFORM (DIAGNOSTIC)');
    print('-' * 80);

    print('\n📍 Raw document contour points:');
    for (int i = 0; i < docCnt.length; i++) {
      final pt = docCnt[i];
      print('   [$i] Point(${pt.x}, ${pt.y})');
    }

    // ===== FIX: Improved _orderPoints function =====
    final ordered = _orderPointsImproved(docCnt);
    print('\n📍 Ordered points (TL, TR, BR, BL):');
    for (int i = 0; i < ordered.length; i++) {
      final pt = ordered[i];
      final labels = ['Top-Left', 'Top-Right', 'Bottom-Right', 'Bottom-Left'];
      print('   [$i] ${labels[i]}: Point(${pt.x}, ${pt.y})');
    }

    final tl = ordered[0];
    final tr = ordered[1];
    final br = ordered[2];
    final bl = ordered[3];

    print('\n📏 Distance calculations:');
    final widthA = (br.x - bl.x).abs();
    final widthB = (tr.x - tl.x).abs();
    final maxWidth = widthA > widthB ? widthA : widthB;
    print('   Width A (bottom): $widthA');
    print('   Width B (top): $widthB');
    print('   Max width: $maxWidth');

    final heightA = (br.y - tr.y).abs();
    final heightB = (bl.y - tl.y).abs();
    final maxHeight = heightA > heightB ? heightA : heightB;
    print('   Height A (right): $heightA');
    print('   Height B (left): $heightB');
    print('   Max height: $maxHeight');

    if (maxWidth <= 0 || maxHeight <= 0) {
      print('\n❌ ERROR: Invalid dimensions calculated!');
      print('   maxWidth: $maxWidth, maxHeight: $maxHeight');
      throw Exception(
        'Perspective transform: Invalid dimensions (width=$maxWidth, height=$maxHeight)',
      );
    }

    print('\n✅ Target warped dimensions: ${maxWidth}×${maxHeight}');

    final dst = cv.VecPoint.fromList([
      cv.Point(0, 0),
      cv.Point(maxWidth, 0),
      cv.Point(maxWidth, maxHeight),
      cv.Point(0, maxHeight),
    ]);

    print('\n📍 Destination points (for warp):');
    for (int i = 0; i < dst.length; i++) {
      final pt = dst[i];
      print('   [$i] Point(${pt.x}, ${pt.y})');
    }

    final transform = cv.getPerspectiveTransform(ordered, dst);
    print('\n✅ Perspective transform matrix calculated');

    final warped = cv.warpPerspective(image, transform, (maxWidth, maxHeight));
    final warpedGray = cv.warpPerspective(gray, transform, (
      maxWidth,
      maxHeight,
    ));

    print('✅ Perspective warp applied');
    print('   Warped dimensions: ${warped.cols}×${warped.rows}');

    if (warped.cols <= 1 || warped.rows <= 1) {
      print('\n❌ ERROR: Warped image is too small!');
      print('   This means the perspective transform is broken');
      print('   Check the ordered points above');
      cv.imwrite('${debugDir.path}/03_warped_BROKEN.jpg', warped);
      throw Exception(
        'Warped image is ${warped.cols}×${warped.rows} (should be larger)',
      );
    }

    cv.imwrite('${debugDir.path}/03_warped.jpg', warped);
    transform.dispose();

    // ============================================================================
    // STEP 5: BINARIZATION
    // ============================================================================
    print('\n' + '-' * 80);
    print('STEP 5: BINARIZATION');
    print('-' * 80);

    cv.Mat blurredMore = cv.gaussianBlur(warpedGray, (7, 7), 0);

    int blockSize = ((warpedGray.cols / 5) ~/ 2) * 2 + 1;
    blockSize = blockSize.clamp(11, 101);
    print('Dynamic block size: $blockSize');

    cv.Mat adaptiveDynamic = cv.adaptiveThreshold(
      blurredMore,
      255,
      cv.ADAPTIVE_THRESH_GAUSSIAN_C,
      cv.THRESH_BINARY_INV,
      blockSize,
      10,
    );
    print('✅ Adaptive threshold applied');
    cv.imwrite('${debugDir.path}/04_adaptive.jpg', adaptiveDynamic);

    final whitePixels = cv.countNonZero(adaptiveDynamic);
    print('   White pixels: $whitePixels');

    // ============================================================================
    // STEP 6: BUBBLE DETECTION
    // ============================================================================
    print('\n' + '-' * 80);
    print('STEP 6: BUBBLE DETECTION');
    print('-' * 80);

    final (bubbleContours, _) = cv.findContours(
      adaptiveDynamic,
      cv.RETR_EXTERNAL,
      cv.CHAIN_APPROX_SIMPLE,
    );
    print('✅ Found ${bubbleContours.length} contours');

    const int minBubbleSize = 15;
    const int maxBubbleSize = 150;
    const double minAspect = 0.75;
    const double maxAspect = 1.35;

    final List<cv.VecPoint> questionCnts = [];

    for (final c in bubbleContours) {
      final rect = cv.boundingRect(c);
      final area = cv.contourArea(c);
      final ar = rect.width / rect.height.toDouble();

      final minArea = minBubbleSize * minBubbleSize * 0.5;
      final maxArea = maxBubbleSize * maxBubbleSize * 1.2;

      bool accepted = true;

      if (rect.width < minBubbleSize || rect.height < minBubbleSize) {
        accepted = false;
      } else if (rect.width > maxBubbleSize || rect.height > maxBubbleSize) {
        accepted = false;
      } else if (ar < minAspect || ar > maxAspect) {
        accepted = false;
      } else if (area < minArea || area > maxArea) {
        accepted = false;
      }

      if (accepted) {
        questionCnts.add(c);
      }
    }

    print('✅ Filtered to ${questionCnts.length} valid bubbles');

    if (questionCnts.isEmpty) {
      print('\n❌ FAILURE: No bubbles detected');
      print('Debug images: ${debugDir.path}');
      throw Exception('No bubbles detected. Check debug images.');
    }

    // ============================================================================
    // STEP 7: GRADING
    // ============================================================================
    print('\n' + '-' * 80);
    print('STEP 7: GRADING');
    print('-' * 80);

    questionCnts.sort((a, b) {
      final ra = cv.boundingRect(a);
      final rb = cv.boundingRect(b);
      return ra.y.compareTo(rb.y);
    });

    final int numQuestions = (questionCnts.length / 5).floor().clamp(1, 100);
    print('✅ Sorted into $numQuestions questions');

    final List<int> userAnswers = List.filled(numQuestions, -1);
    final List<bool> isCorrect = List.filled(numQuestions, false);
    int correct = 0;

    final cv.Mat paper = warped.clone();

    for (int q = 0; q < numQuestions; q++) {
      final start = q * 5;
      final end = (start + 5).clamp(0, questionCnts.length);
      final currentRow = questionCnts.sublist(start, end);

      currentRow.sort((a, b) {
        final ra = cv.boundingRect(a);
        final rb = cv.boundingRect(b);
        return ra.x.compareTo(rb.x);
      });

      int bubbled = -1;
      double maxTotal = -1;

      for (int j = 0; j < currentRow.length; j++) {
        final mask = cv.Mat.zeros(
          adaptiveDynamic.rows,
          adaptiveDynamic.cols,
          cv.MatType.CV_8UC1,
        );
        final r = cv.boundingRect(currentRow[j]);
        final center = cv.Point(r.x + r.width ~/ 2, r.y + r.height ~/ 2);
        final radius = (r.width ~/ 2).clamp(8, 50);
        cv.circle(mask, center, radius, cv.Scalar(255), thickness: -1);

        final masked = cv.bitwiseAND(
          adaptiveDynamic,
          adaptiveDynamic,
          mask: mask,
        );
        final total = cv.countNonZero(masked);

        if (total > maxTotal) {
          maxTotal = total.toDouble();
          bubbled = j;
        }
        mask.dispose();
        masked.dispose();
      }

      userAnswers[q] = bubbled;

      final key = kAnswerKey[q] ?? 0;
      if (bubbled == key) {
        correct++;
        isCorrect[q] = true;
        final r = cv.boundingRect(currentRow[key]);
        final center = cv.Point(r.x + r.width ~/ 2, r.y + r.height ~/ 2);
        cv.circle(
          paper,
          center,
          (r.width ~/ 2) + 4,
          cv.Scalar(0, 255, 0),
          thickness: 4,
        );
      } else {
        final rk = cv.boundingRect(currentRow[key]);
        final ck = cv.Point(rk.x + rk.width ~/ 2, rk.y + rk.height ~/ 2);
        cv.circle(
          paper,
          ck,
          (rk.width ~/ 2) + 4,
          cv.Scalar(0, 0, 255),
          thickness: 4,
        );

        if (bubbled >= 0) {
          final rb = cv.boundingRect(currentRow[bubbled]);
          final cb = cv.Point(rb.x + rb.width ~/ 2, rb.y + rb.height ~/ 2);
          cv.circle(
            paper,
            cb,
            (rb.width ~/ 2) + 4,
            cv.Scalar(0, 0, 255),
            thickness: 4,
          );
        }
      }
    }

    final score = (correct / numQuestions) * 100.0;

    cv.putText(
      paper,
      'Score: ${score.toStringAsFixed(1)}%  ($correct/$numQuestions)',
      cv.Point(10, 40),
      cv.FONT_HERSHEY_SIMPLEX,
      1.2,
      cv.Scalar(0, 0, 255),
      thickness: 3,
    );

    final resultPath = '${debugDir.path}/05_result_annotated.jpg';
    cv.imwrite(resultPath, paper);

    print('\n' + '=' * 80);
    print('=== PROCESSING COMPLETE ===');
    print('=' * 80);
    print('✅ Score: ${score.toStringAsFixed(1)}% ($correct/$numQuestions)');
    print('✅ Debug images: ${debugDir.path}');
    print('=' * 80 + '\n');

    // Cleanup
    image.dispose();
    gray.dispose();
    blurred.dispose();
    edged.dispose();
    warped.dispose();
    warpedGray.dispose();
    adaptiveDynamic.dispose();
    paper.dispose();

    return OmrResult(
      score: score,
      correct: correct,
      totalQuestions: numQuestions,
      userAnswers: userAnswers,
      isCorrect: isCorrect,
      processedImagePath: resultPath,
      debugDir: debugDir.path,
    );
  }

  /// ✅ IMPROVED VERSION: Correctly orders 4 points as TL, TR, BR, BL
  static cv.VecPoint _orderPointsImproved(cv.VecPoint pts) {
    print('\n🔧 _orderPointsImproved() called');
    // Convert VecPoint to list of Points
    final List<cv.Point> points = [];
    for (int i = 0; i < pts.length; i++) {
      points.add(pts[i]);
    }

    print(
      '   Input points: ${points.map((p) => '(${p.x},${p.y})').join(', ')}',
    );

    if (points.length != 4) {
      throw Exception('Expected 4 points, got ${points.length}');
    }

    // Step 1: Find top-left and bottom-right by sum of coordinates
    // Top-left has smallest sum, bottom-right has largest sum
    points.sort((a, b) => (a.x + a.y).compareTo(b.x + b.y));
    final tl = points[0];
    final br = points[3];

    print('   TL (min sum): (${tl.x}, ${tl.y})');
    print('   BR (max sum): (${br.x}, ${br.y})');

    // Step 2: Find top-right and bottom-left by difference of coordinates
    // Top-right has smallest (x - y), bottom-left has largest (x - y)
    points.sort((a, b) => (a.x - a.y).compareTo(b.x - b.y));
    final tr = points[3];
    final bl = points[0];

    print('   TR (max diff): (${tr.x}, ${tr.y})');
    print('   BL (min diff): (${bl.x}, ${bl.y})');

    final orderedList = [tl, tr, br, bl];
    final ordered = cv.VecPoint.fromList(orderedList);

    print(
      '   ✅ Ordered: TL(${tl.x},${tl.y}) → TR(${tr.x},${tr.y}) → BR(${br.x},${br.y}) → BL(${bl.x},${bl.y})',
    );

    return ordered;
  }

  static Future generateSampleSheet({bool fillCorrect = true}) async {
    final img = img_pkg.Image(width: 600, height: 800);
    img_pkg.fill(img, color: img_pkg.ColorRgb8(255, 255, 255));
    img_pkg.drawString(
      img,
      'OMR SAMPLE - 5 Questions',
      font: img_pkg.arial24,
      x: 120,
      y: 30,
      color: img_pkg.ColorRgb8(0, 0, 0),
    );
    img_pkg.drawString(
      img,
      'Fill bubbles completely with dark mark',
      font: img_pkg.arial14,
      x: 80,
      y: 70,
      color: img_pkg.ColorRgb8(80, 80, 80),
    );

    const int startY = 120;
    const int rowHeight = 110;
    const int bubbleRadius = 22;
    const int leftMargin = 80;
    const int colSpacing = 85;

    for (int q = 0; q < 5; q++) {
      final y = startY + q * rowHeight;
      img_pkg.drawString(
        img,
        'Q${q + 1}',
        font: img_pkg.arial14,
        x: 20,
        y: y + 15,
        color: img_pkg.ColorRgb8(0, 0, 0),
      );

      for (int opt = 0; opt < 5; opt++) {
        final x = leftMargin + opt * colSpacing;
        final cx = x + 30;
        final cy = y + 35;

        img_pkg.drawCircle(
          img,
          x: cx,
          y: cy,
          radius: bubbleRadius,
          color: img_pkg.ColorRgb8(0, 0, 0),
        );

        final label = String.fromCharCode(65 + opt);
        img_pkg.drawString(
          img,
          label,
          font: img_pkg.arial14,
          x: x + 22,
          y: y + 75,
          color: img_pkg.ColorRgb8(0, 0, 0),
        );

        bool shouldFill = false;
        if (fillCorrect) {
          shouldFill = (kAnswerKey[q] == opt);
        } else {
          final studentAnswers = [1, 4, 0, 2, 1];
          shouldFill = (studentAnswers[q] == opt);
        }

        if (shouldFill) {
          img_pkg.fillCircle(
            img,
            x: cx,
            y: cy,
            radius: bubbleRadius - 4,
            color: img_pkg.ColorRgb8(0, 0, 0),
          );
        }
      }
    }

    img_pkg.drawRect(
      img,
      x1: 10,
      y1: 10,
      x2: 589,
      y2: 789,
      color: img_pkg.ColorRgb8(0, 0, 0),
    );

    final pngBytes = img_pkg.encodePng(img);
    final dir = await getTemporaryDirectory();
    final samplePath =
        '${dir.path}/omr_sample_${DateTime.now().millisecondsSinceEpoch}.png';
    await File(samplePath).writeAsBytes(pngBytes);

    return samplePath;
  }
}
