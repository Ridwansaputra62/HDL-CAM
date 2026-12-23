package com.hdl.hdl_cam

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import androidx.annotation.OptIn
import androidx.core.content.FileProvider
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.effect.TextureOverlay
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import com.google.common.collect.ImmutableList
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.graphics.PixelFormat
import android.media.Image
import android.media.ImageReader
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import android.view.PixelCopy
import android.view.WindowManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper

@OptIn(UnstableApi::class)
class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.hdl.hdl_cam/video_watermark"
    private val DEVICE_CHANNEL = "com.hdl.hdl_cam/device"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(true)
                }
                "getUltraWideInfo" -> {
                    try {
                        result.success(getUltraWideCameraInfo())
                    } catch (e: Exception) {
                        result.success(
                            mapOf(
                                "hasLogicalZoomOut" to false,
                                "minZoomRatio" to 1.0,
                                "primaryCameraId" to "",
                                "ultraWideCameraId" to "",
                                "ultraWideZoomFactor" to 1.0
                            )
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getVideoDimensions" -> {
                    val inputPath = call.argument<String>("inputPath")
                    if (inputPath == null) {
                        result.error("INVALID_ARGS", "inputPath required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val inputFile = File(inputPath)
                        if (!inputFile.exists()) {
                            result.error("FILE_NOT_FOUND", "Input video not found: $inputPath", null)
                            return@setMethodCallHandler
                        }
                        val retriever = MediaMetadataRetriever()
                        retriever.setDataSource(inputFile.absolutePath)
                        val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                        val widthStr = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                        val heightStr = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                        var w = widthStr?.toIntOrNull() ?: 1080
                        var h = heightStr?.toIntOrNull() ?: 1920
                        if (rotation == 90 || rotation == 270) {
                            val temp = w
                            w = h
                            h = temp
                        }
                        retriever.release()
                        result.success(mapOf("width" to w, "height" to h, "rotation" to rotation))
                    } catch (e: Exception) {
                        result.error("GET_DIMENSIONS_ERROR", e.message, null)
                    }
                }
                "getVideoThumbnail" -> {
                    val videoPath = call.argument<String>("videoPath")
                    val force = call.argument<Boolean>("force") ?: false
                    if (videoPath == null) {
                        result.error("INVALID_ARGS", "videoPath required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(videoPath)
                        if (!file.exists()) {
                            result.error("FILE_NOT_FOUND", "Video file not found", null)
                            return@setMethodCallHandler
                        }
                        val thumbPath = videoPath.substringBeforeLast('.') + "_thumb.jpg"
                        val thumbFile = File(thumbPath)
                        if (!force && thumbFile.exists() && thumbFile.length() > 1000) {
                            result.success(thumbPath)
                            return@setMethodCallHandler
                        }
                        val retriever = MediaMetadataRetriever()
                        retriever.setDataSource(file.absolutePath)
                        val frame = retriever.getFrameAtTime(500000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            ?: retriever.frameAtTime
                        if (frame != null) {
                            val fos = FileOutputStream(thumbFile)
                            frame.compress(Bitmap.CompressFormat.JPEG, 85, fos)
                            fos.flush()
                            fos.close()
                            retriever.release()
                            result.success(thumbPath)
                        } else {
                            retriever.release()
                            result.error("FRAME_NULL", "Could not extract video frame", null)
                        }
                    } catch (e: Exception) {
                        result.error("THUMB_ERROR", e.message, null)
                    }
                }
                "getVideoDuration" -> {
                    val videoPath = call.argument<String>("videoPath")
                    if (videoPath == null) {
                        result.error("INVALID_ARGS", "videoPath required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(videoPath)
                        if (!file.exists()) {
                            result.error("FILE_NOT_FOUND", "Video file not found", null)
                            return@setMethodCallHandler
                        }
                        val retriever = MediaMetadataRetriever()
                        retriever.setDataSource(file.absolutePath)
                        val durStr = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                        retriever.release()
                        val durationMs = durStr?.toLongOrNull() ?: 0L
                        result.success(durationMs)
                    } catch (e: Exception) {
                        result.error("DURATION_ERROR", e.message, null)
                    }
                }
                "applyVideoWatermark" -> {
                    val inputPath = call.argument<String>("inputPath")
                    val outputPath = call.argument<String>("outputPath")
                    val watermarkPngPath = call.argument<String>("watermarkPngPath")
                    val targetAspectRatio = call.argument<Double>("targetAspectRatio")?.toFloat()
                    val targetWidthArg = call.argument<Int>("targetWidth")
                    val targetHeightArg = call.argument<Int>("targetHeight")
                    val isFrontCamera = call.argument<Boolean>("isFrontCamera") ?: false

                    if (inputPath == null || outputPath == null) {
                        result.error("INVALID_ARGS", "inputPath and outputPath required", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val inputFile = File(inputPath)
                        if (!inputFile.exists()) {
                            result.error("FILE_NOT_FOUND", "Input video not found: $inputPath", null)
                            return@setMethodCallHandler
                        }

                        val mediaItem = MediaItem.fromUri(Uri.fromFile(inputFile))
                        val effectsList = mutableListOf<Effect>()

                        // Inspect raw video frame dimensions to accurately match target aspect ratio & overlay scale
                        var rawVideoWidth = 1080
                        var rawVideoHeight = 1920
                        try {
                            val inputRetriever = MediaMetadataRetriever()
                            inputRetriever.setDataSource(inputFile.absolutePath)
                            val rotation = inputRetriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                            val widthStr = inputRetriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                            val heightStr = inputRetriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                            if (widthStr != null && heightStr != null) {
                                val w = widthStr.toInt()
                                val h = heightStr.toInt()
                                if (rotation == 90 || rotation == 270) {
                                    rawVideoWidth = h
                                    rawVideoHeight = w
                                } else {
                                    rawVideoWidth = w
                                    rawVideoHeight = h
                                }
                            }
                            inputRetriever.release()
                        } catch (e: Exception) {
                            android.util.Log.w("VideoWatermark", "Could not extract video dimensions: ${e.message}")
                        }

                        // Target dimensions for output video & watermark alignment (16-pixel macroblock aligned for H.264)
                        val rawTargetW: Int
                        val rawTargetH: Int
                        if (targetWidthArg != null && targetHeightArg != null && targetWidthArg > 0 && targetHeightArg > 0) {
                            rawTargetW = targetWidthArg
                            rawTargetH = targetHeightArg
                        } else if (targetAspectRatio != null && targetAspectRatio > 0f) {
                            val rawAspect = rawVideoWidth.toFloat() / rawVideoHeight.toFloat()
                            if (rawAspect > targetAspectRatio) {
                                rawTargetW = (rawVideoHeight * targetAspectRatio).toInt()
                                rawTargetH = rawVideoHeight
                            } else {
                                rawTargetW = rawVideoWidth
                                rawTargetH = (rawVideoWidth / targetAspectRatio).toInt()
                            }
                        } else {
                            rawTargetW = rawVideoWidth
                            rawTargetH = rawVideoHeight
                        }
                        val targetWidth = (((rawTargetW + 8) / 16) * 16).coerceAtLeast(16)
                        val targetHeight = (((rawTargetH + 8) / 16) * 16).coerceAtLeast(16)

                        // 1. Slight overscan (1.5%) + Precise Crop & Scale Effect matching exact output dimensions
                        // Eliminates any 1-2px hardware sensor/macroblock black edge line at the top/sides of the frame
                        effectsList.add(
                            ScaleAndRotateTransformation.Builder()
                                .setScale(1.015f, 1.015f)
                                .build()
                        )
                        effectsList.add(Presentation.createForWidthAndHeight(targetWidth, targetHeight, Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP))

                        if (isFrontCamera) {
                            effectsList.add(MatrixTransformation { _ ->
                                Matrix().apply { setScale(-1f, 1f) }
                            })
                        }

                        // 2. Transparent Watermark Overlay (Exact 1:1 match with output resolution)
                        if (watermarkPngPath != null) {
                            val wmFile = File(watermarkPngPath)
                            if (wmFile.exists()) {
                                val opts = BitmapFactory.Options().apply {
                                    inScaled = false
                                    inPreferredConfig = Bitmap.Config.ARGB_8888
                                }
                                val bitmap = BitmapFactory.decodeFile(watermarkPngPath, opts)
                                if (bitmap != null) {
                                    val finalBitmap = if (bitmap.width != targetWidth || bitmap.height != targetHeight) {
                                        Bitmap.createScaledBitmap(bitmap, targetWidth, targetHeight, true)
                                    } else {
                                        bitmap
                                    }
                                    val overlay = BitmapOverlay.createStaticBitmapOverlay(finalBitmap)
                                    effectsList.add(OverlayEffect(ImmutableList.of<TextureOverlay>(overlay)))
                                }
                            }
                        }

                        val effects = Effects(listOf(), effectsList)
                        val editedMediaItem = EditedMediaItem.Builder(mediaItem)
                            .setEffects(effects)
                            .build()

                        val outputFile = File(outputPath)
                        outputFile.parentFile?.mkdirs()
                        if (outputFile.exists()) {
                            outputFile.delete()
                        }

                        android.util.Log.d("VideoWatermark", "Starting transform: input=$inputPath, output=$outputPath, effects=${effectsList.size}")

                        val transformer = Transformer.Builder(applicationContext)
                            .setVideoMimeType(MimeTypes.VIDEO_H264)
                            .addListener(object : Transformer.Listener {
                                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                                    android.util.Log.d("VideoWatermark", "Transform completed successfully: $outputPath")
                                    // Generate companion thumbnail
                                    try {
                                        val retriever = MediaMetadataRetriever()
                                        retriever.setDataSource(outputPath)
                                        val frame = retriever.getFrameAtTime(100000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                                        if (frame != null) {
                                            val thumbPath = outputPath.substringBeforeLast('.') + "_thumb.jpg"
                                            val fos = FileOutputStream(File(thumbPath))
                                            frame.compress(Bitmap.CompressFormat.JPEG, 85, fos)
                                            fos.flush()
                                            fos.close()
                                        }
                                        retriever.release()
                                    } catch (e: Exception) {
                                        android.util.Log.e("VideoWatermark", "Thumbnail generation error", e)
                                    }

                                    runOnUiThread {
                                        result.success(outputPath)
                                    }
                                }

                                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                                    android.util.Log.e("VideoWatermark", "Transform failed", exportException)
                                    runOnUiThread {
                                        result.error("TRANSFORM_ERROR", exportException.message, null)
                                    }
                                }
                            })
                            .build()

                        transformer.start(editedMediaItem, outputPath)
                    } catch (e: Exception) {
                        android.util.Log.e("VideoWatermark", "Setup exception", e)
                        result.error("EXCEPTION", e.message, null)
                    }
                }
                "openVideo" -> {
                    val videoPath = call.argument<String>("videoPath")
                    if (videoPath != null) {
                        try {
                            val videoFile = File(videoPath)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                videoFile
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "video/*")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_ARGS", "videoPath required", null)
                    }
                }
                "renderCollageVideo" -> {
                    val rawSlots = call.argument<List<Map<String, Any>>>("videoSlots")
                    val singleVideoPath = call.argument<String>("videoPath")
                    val outputPath = call.argument<String>("outputPath")
                    val overlayPngPath = call.argument<String>("overlayPngPath")
                    val collageWidth = call.argument<Int>("collageWidth") ?: 1080
                    val collageHeight = call.argument<Int>("collageHeight") ?: 1920

                    if (outputPath == null || overlayPngPath == null) {
                        result.error("INVALID_ARGS", "outputPath and overlayPngPath required", null)
                        return@setMethodCallHandler
                    }

                    val overlayFile = File(overlayPngPath)
                    if (!overlayFile.exists()) {
                        result.error("FILE_NOT_FOUND", "Overlay not found: $overlayPngPath", null)
                        return@setMethodCallHandler
                    }

                    class VideoSlotInfo(
                        val path: String,
                        val file: File,
                        val slotX: Float,
                        val slotY: Float,
                        val slotWidth: Float,
                        val slotHeight: Float,
                        val cropScale: Float,
                        val cropOffsetX: Float,
                        val cropOffsetY: Float,
                        var durationMs: Long = 5000L,
                        var rawWidth: Int = 1080,
                        var rawHeight: Int = 1920,
                        val frames: MutableList<Bitmap> = mutableListOf()
                    )

                    val slotsList = mutableListOf<VideoSlotInfo>()

                    if (rawSlots != null && rawSlots.isNotEmpty()) {
                        for (rawSlot in rawSlots) {
                            val vPath = rawSlot["videoPath"] as? String ?: continue
                            val f = File(vPath)
                            if (!f.exists()) continue
                            val sx = (rawSlot["slotX"] as? Number ?: 0.0).toFloat()
                            val sy = (rawSlot["slotY"] as? Number ?: 0.0).toFloat()
                            val sw = (rawSlot["slotWidth"] as? Number ?: collageWidth.toDouble()).toFloat()
                            val sh = (rawSlot["slotHeight"] as? Number ?: collageHeight.toDouble()).toFloat()
                            val cs = (rawSlot["cropScale"] as? Number ?: 1.0).toFloat()
                            val ox = (rawSlot["cropOffsetX"] as? Number ?: 0.0).toFloat()
                            val oy = (rawSlot["cropOffsetY"] as? Number ?: 0.0).toFloat()
                            slotsList.add(VideoSlotInfo(vPath, f, sx, sy, sw, sh, cs, ox, oy))
                        }
                    } else if (singleVideoPath != null) {
                        val f = File(singleVideoPath)
                        if (f.exists()) {
                            val sx = (call.argument<Double>("slotX") ?: 0.0).toFloat()
                            val sy = (call.argument<Double>("slotY") ?: 0.0).toFloat()
                            val sw = (call.argument<Double>("slotWidth") ?: collageWidth.toDouble()).toFloat()
                            val sh = (call.argument<Double>("slotHeight") ?: collageHeight.toDouble()).toFloat()
                            val cs = (call.argument<Double>("cropScale") ?: 1.0).toFloat()
                            val ox = (call.argument<Double>("cropOffsetX") ?: 0.0).toFloat()
                            val oy = (call.argument<Double>("cropOffsetY") ?: 0.0).toFloat()
                            slotsList.add(VideoSlotInfo(singleVideoPath, f, sx, sy, sw, sh, cs, ox, oy))
                        }
                    }

                    if (slotsList.isEmpty()) {
                        result.error("NO_VALID_SLOTS", "No valid video files found in slots", null)
                        return@setMethodCallHandler
                    }

                    Thread {
                        try {
                            var maxDurationMs = 0L
                            var longestSlot = slotsList[0]

                            // Pre-extract frames at 10 fps for all video slots using MediaExtractor + MediaCodec
                            for (slot in slotsList) {
                                try {
                                    val r = MediaMetadataRetriever()
                                    val fis = FileInputStream(slot.file)
                                    r.setDataSource(fis.fd, 0, slot.file.length())
                                    fis.close()
                                    val ws = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
                                    val hs = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
                                    val rot = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                                    val dur = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
                                    if (dur != null && dur > 0) slot.durationMs = dur
                                    if (ws != null && hs != null) {
                                        if (rot == 90 || rot == 270) {
                                            slot.rawWidth = hs
                                            slot.rawHeight = ws
                                        } else {
                                            slot.rawWidth = ws
                                            slot.rawHeight = hs
                                        }
                                    }
                                    r.release()
                                } catch (e: Exception) {
                                    android.util.Log.w("CollageVideo", "Probing metadata error for ${slot.path}: ${e.message}")
                                }

                                if (slot.durationMs > maxDurationMs) {
                                    maxDurationMs = slot.durationMs
                                    longestSlot = slot
                                }

                                val targetW = slot.slotWidth.toInt().coerceIn(180, 540)
                                val targetH = slot.slotHeight.toInt().coerceIn(180, 720)
                                val extracted = extractVideoFrames(slot.file, slot.durationMs, targetW, targetH, 12)
                                slot.frames.addAll(extracted)

                                // Fallback to thumbnail from disk if no frames extracted
                                if (slot.frames.isEmpty()) {
                                    val thumbFile = File(slot.path.substringBeforeLast('.') + "_thumb.jpg")
                                    val fallback = if (thumbFile.exists()) BitmapFactory.decodeFile(thumbFile.absolutePath) else null
                                    if (fallback != null) {
                                        slot.frames.add(fallback)
                                    }
                                }
                            }

                            if (maxDurationMs <= 0L) maxDurationMs = 5000L

                            // Load the collage background bitmap (contains header, footer, notes, and photos)
                            val overlayBitmap = BitmapFactory.decodeFile(overlayPngPath)
                            val collageBackground = if (overlayBitmap != null) {
                                if (overlayBitmap.width != collageWidth || overlayBitmap.height != collageHeight) {
                                    Bitmap.createScaledBitmap(overlayBitmap, collageWidth, collageHeight, true)
                                } else {
                                    overlayBitmap
                                }
                            } else {
                                null
                            }

                            // Double-buffered dynamic compositor overlay: draws collage background + moving video frames.
                            // Alternating buffers guarantees overlayBitmap.equals(lastBitmap) is always false,
                            // forcing Media3 Transformer to re-upload the OpenGL texture on every single frame!
                            val dynamicOverlay = object : BitmapOverlay() {
                                private val bufferA = Bitmap.createBitmap(collageWidth, collageHeight, Bitmap.Config.ARGB_8888)
                                private val bufferB = Bitmap.createBitmap(collageWidth, collageHeight, Bitmap.Config.ARGB_8888)
                                private var useBufferA = false

                                private val paint = android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG)
                                private val borderPaint = android.graphics.Paint().apply {
                                    style = android.graphics.Paint.Style.STROKE
                                    strokeWidth = 3f
                                    color = android.graphics.Color.parseColor("#E2C474")
                                    isAntiAlias = true
                                }

                                fun recycleBuffers() {
                                    try { bufferA.recycle() } catch (_: Exception) {}
                                    try { bufferB.recycle() } catch (_: Exception) {}
                                }

                                override fun getBitmap(presentationTimeUs: Long): Bitmap {
                                    useBufferA = !useBufferA
                                    val canvasBitmap = if (useBufferA) bufferA else bufferB
                                    val canvas = android.graphics.Canvas(canvasBitmap)

                                    // A. Base collage background (always drawn first)
                                    if (collageBackground != null) {
                                        canvas.drawBitmap(collageBackground, 0f, 0f, paint)
                                    } else {
                                        canvas.drawColor(android.graphics.Color.WHITE)
                                    }

                                    // B. Draw each video slot frame directly on top of the slot rectangle
                                    val timeMs = presentationTimeUs / 1000L
                                    for (slot in slotsList) {
                                        if (slot.frames.isEmpty()) continue
                                        val frameIdx = ((timeMs / 1000f) * 12).toInt() % slot.frames.size
                                        val frameToDraw = slot.frames[frameIdx]

                                        val fWidth = frameToDraw.width.toFloat()
                                        val fHeight = frameToDraw.height.toFloat()
                                        val fAspect = fWidth / fHeight
                                        val sAspect = slot.slotWidth / slot.slotHeight

                                        var cropW = fWidth
                                        var cropH = fHeight
                                        if (fAspect > sAspect) {
                                            cropW = fHeight * sAspect
                                        } else {
                                            cropH = fWidth / sAspect
                                        }
                                        val scale = slot.cropScale.coerceAtLeast(0.1f)
                                        cropW = (cropW / scale).coerceIn(10f, fWidth)
                                        cropH = (cropH / scale).coerceIn(10f, fHeight)

                                        val cX = (fWidth / 2f) + (slot.cropOffsetX * (fWidth - cropW) / 2f)
                                        val cY = (fHeight / 2f) + (slot.cropOffsetY * (fHeight - cropH) / 2f)
                                        val left = (cX - cropW / 2f).coerceIn(0f, fWidth - cropW)
                                        val top = (cY - cropH / 2f).coerceIn(0f, fHeight - cropH)

                                        val srcRect = android.graphics.Rect(left.toInt(), top.toInt(), (left + cropW).toInt(), (top + cropH).toInt())
                                        val dstRect = android.graphics.RectF(slot.slotX, slot.slotY, slot.slotX + slot.slotWidth, slot.slotY + slot.slotHeight)
                                        canvas.drawBitmap(frameToDraw, srcRect, dstRect, paint)
                                        canvas.drawRect(dstRect, borderPaint)
                                    }

                                    return canvasBitmap
                                }
                            }

                            val cleanup = {
                                for (slot in slotsList) {
                                    for (bm in slot.frames) {
                                        try { bm.recycle() } catch (_: Exception) {}
                                    }
                                    slot.frames.clear()
                                }
                                try { collageBackground?.recycle() } catch (_: Exception) {}
                                try { dynamicOverlay.recycleBuffers() } catch (_: Exception) {}
                            }

                            val outputFile = File(outputPath)
                            outputFile.parentFile?.mkdirs()
                            if (outputFile.exists()) {
                                outputFile.delete()
                            }

                            val listener = object : Transformer.Listener {
                                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                                    cleanup()
                                    android.util.Log.d("CollageVideo", "Collage transform completed: $outputPath")
                                    try {
                                        val fis = java.io.FileInputStream(outputFile)
                                        val retriever = MediaMetadataRetriever()
                                        retriever.setDataSource(fis.fd)
                                        fis.close()
                                        val frame = retriever.getFrameAtTime(100000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                                            ?: retriever.frameAtTime
                                        if (frame != null) {
                                            val thumbPath = outputPath.substringBeforeLast('.') + "_thumb.jpg"
                                            val fos = FileOutputStream(File(thumbPath))
                                            frame.compress(Bitmap.CompressFormat.JPEG, 85, fos)
                                            fos.flush()
                                            fos.close()
                                        }
                                        retriever.release()
                                    } catch (e: Exception) {
                                        android.util.Log.e("CollageVideo", "Thumbnail error", e)
                                    }

                                    runOnUiThread {
                                        result.success(outputPath)
                                    }
                                }

                                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                                    cleanup()
                                    android.util.Log.e("CollageVideo", "Collage transform error", exportException)
                                    runOnUiThread {
                                        result.error("TRANSFORM_ERROR", exportException.message, null)
                                    }
                                }
                            }

                            runOnUiThread {
                                try {
                                    val transformer = Transformer.Builder(applicationContext)
                                        .setVideoMimeType(MimeTypes.VIDEO_H264)
                                        .addListener(listener)
                                        .build()

                                    val mediaItem = MediaItem.fromUri(Uri.fromFile(longestSlot.file))
                                    val effectsList = mutableListOf<Effect>()
                                    effectsList.add(Presentation.createForWidthAndHeight(collageWidth, collageHeight, Presentation.LAYOUT_SCALE_TO_FIT))
                                    effectsList.add(OverlayEffect(ImmutableList.of<TextureOverlay>(dynamicOverlay)))

                                    val editedMediaItem = EditedMediaItem.Builder(mediaItem)
                                        .setEffects(Effects(listOf(), effectsList))
                                        .build()

                                    android.util.Log.d("CollageVideo", "Starting collage transform: slots=${slotsList.size}, maxDuration=${maxDurationMs}ms, frames=${longestSlot.frames.size}, output=$outputPath")
                                    transformer.start(editedMediaItem, outputPath)
                                } catch (e: Exception) {
                                    cleanup()
                                    android.util.Log.e("CollageVideo", "Transformer start exception", e)
                                    result.error("EXCEPTION", e.message, null)
                                }
                            }
                        } catch (e: Exception) {
                            android.util.Log.e("CollageVideo", "Setup thread exception", e)
                            runOnUiThread {
                                result.error("EXCEPTION", e.message, null)
                            }
                        }
                    }.start()
                }
                "recordCollagePreview" -> {
                    val rectLeft = call.argument<Int>("rectLeft") ?: 0
                    val rectTop = call.argument<Int>("rectTop") ?: 0
                    val rectWidth = call.argument<Int>("rectWidth") ?: 0
                    val rectHeight = call.argument<Int>("rectHeight") ?: 0
                    val durationMs = (call.argument<Number>("durationMs")?.toLong() ?: 5000L).coerceIn(1000L, 30000L)
                    val audioPath = call.argument<String>("audioPath")
                    val outputPath = call.argument<String>("outputPath")
                    val fps = (call.argument<Int>("fps") ?: 20).coerceIn(10, 30)

                    if (outputPath == null || audioPath == null || rectWidth <= 0 || rectHeight <= 0) {
                        result.error("INVALID_ARGS", "Missing required arguments for recordCollagePreview", null)
                        return@setMethodCallHandler
                    }

                    val audioFile = File(audioPath)
                    if (!audioFile.exists()) {
                        result.error("FILE_NOT_FOUND", "Audio source file not found: $audioPath", null)
                        return@setMethodCallHandler
                    }

                    if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.O) {
                        result.error("UNSUPPORTED_VERSION", "Screen recording requires Android 8.0+", null)
                        return@setMethodCallHandler
                    }

                    val currentWindow = activity?.window ?: window
                    if (currentWindow == null) {
                        result.error("NO_WINDOW", "Activity window is null", null)
                        return@setMethodCallHandler
                    }

                    val decorView = currentWindow.decorView
                    val winWidth = decorView.width.coerceAtLeast(1)
                    val winHeight = decorView.height.coerceAtLeast(1)

                    val clampLeft = rectLeft.coerceIn(0, (winWidth - 4).coerceAtLeast(0))
                    val clampTop = rectTop.coerceIn(0, (winHeight - 4).coerceAtLeast(0))
                    val clampRight = (rectLeft + rectWidth).coerceIn(clampLeft + 2, winWidth)
                    val clampBottom = (rectTop + rectHeight).coerceIn(clampTop + 2, winHeight)

                    val srcRect = android.graphics.Rect(clampLeft, clampTop, clampRight, clampBottom)
                    val captureW = (srcRect.width() / 2) * 2
                    val captureH = (srcRect.height() / 2) * 2

                    if (captureW <= 0 || captureH <= 0) {
                        result.error("INVALID_RECT", "Clamped capture rectangle is empty", null)
                        return@setMethodCallHandler
                    }

                    // Target video dimensions (capped at 1080p width to optimize encoding speed and compatibility)
                    var targetW = captureW
                    var targetH = captureH
                    if (targetW > 1080) {
                        val scale = 1080f / targetW.toFloat()
                        targetW = 1080
                        targetH = (((captureH * scale).toInt() / 2) * 2).coerceAtLeast(2)
                    }

                    val totalFrames = ((durationMs / 1000f) * fps).toInt().coerceIn(10, 600)
                    val frameIntervalMs = 1000L / fps

                    val tempDir = File(applicationContext.cacheDir, "collage_rec_${System.currentTimeMillis()}")
                    tempDir.mkdirs()

                    val captureThread = HandlerThread("PixelCopyRecordThread")
                    captureThread.start()
                    val captureHandler = Handler(captureThread.looper)

                    val captureBitmap = Bitmap.createBitmap(srcRect.width(), srcRect.height(), Bitmap.Config.ARGB_8888)
                    val capturedFrameFiles = mutableListOf<File>()

                    var frameCount = 0
                    var isFinished = false

                    fun finishRecording() {
                        if (isFinished) return
                        isFinished = true
                        captureThread.quitSafely()
                        try { captureBitmap.recycle() } catch (_: Exception) {}

                        if (capturedFrameFiles.isEmpty()) {
                            runOnUiThread {
                                result.error("NO_FRAMES", "No frames were captured from screen", null)
                            }
                            return
                        }

                        encodeCapturedFrames(
                            capturedFrameFiles,
                            audioFile,
                            outputPath,
                            targetW,
                            targetH,
                            durationMs,
                            fps,
                            tempDir,
                            result
                        )
                    }

                    fun captureNextStep() {
                        if (isFinished || frameCount >= totalFrames) {
                            finishRecording()
                            return
                        }

                        val stepStartTime = System.currentTimeMillis()
                        try {
                            PixelCopy.request(currentWindow, srcRect, captureBitmap, { copyResult ->
                                if (copyResult == PixelCopy.SUCCESS) {
                                    try {
                                        val frameFile = File(tempDir, "frame_%04d.jpg".format(frameCount))
                                        val fos = FileOutputStream(frameFile)
                                        if (captureBitmap.width != targetW || captureBitmap.height != targetH) {
                                            val scaled = Bitmap.createScaledBitmap(captureBitmap, targetW, targetH, true)
                                            scaled.compress(Bitmap.CompressFormat.JPEG, 90, fos)
                                            if (scaled != captureBitmap) scaled.recycle()
                                        } else {
                                            captureBitmap.compress(Bitmap.CompressFormat.JPEG, 90, fos)
                                        }
                                        fos.flush()
                                        fos.close()
                                        capturedFrameFiles.add(frameFile)
                                    } catch (e: Exception) {
                                        android.util.Log.w("CollageRecord", "Error saving frame $frameCount: ${e.message}")
                                    }
                                } else {
                                    android.util.Log.w("CollageRecord", "PixelCopy code $copyResult at frame $frameCount")
                                }

                                frameCount++
                                val elapsed = System.currentTimeMillis() - stepStartTime
                                val delay = (frameIntervalMs - elapsed).coerceAtLeast(5L)
                                captureHandler.postDelayed({ captureNextStep() }, delay)
                            }, captureHandler)
                        } catch (e: Exception) {
                            android.util.Log.e("CollageRecord", "PixelCopy exception: ${e.message}")
                            finishRecording()
                        }
                    }

                    captureHandler.post { captureNextStep() }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun encodeCapturedFrames(
        frameFiles: List<File>,
        audioFile: File,
        outputPath: String,
        targetW: Int,
        targetH: Int,
        durationMs: Long,
        fps: Int,
        tempDir: File,
        methodResult: MethodChannel.Result
    ) {
        val outputFile = File(outputPath)
        outputFile.parentFile?.mkdirs()
        if (outputFile.exists()) outputFile.delete()

        val totalFrames = frameFiles.size

        // Custom double-buffered dynamic overlay feeding recorded screen frames
        val recordingOverlay = object : BitmapOverlay() {
            private val bufferA = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            private val bufferB = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            private var useBufferA = false
            private var lastLoadedIdx = -1

            fun recycleBuffers() {
                try { bufferA.recycle() } catch (_: Exception) {}
                try { bufferB.recycle() } catch (_: Exception) {}
            }

            override fun getBitmap(presentationTimeUs: Long): Bitmap {
                val idx = ((presentationTimeUs.toDouble() / 1000000.0) * fps).toInt().coerceIn(0, totalFrames - 1)
                if (idx != lastLoadedIdx) {
                    lastLoadedIdx = idx
                    val file = frameFiles[idx]
                    try {
                        val decoded = BitmapFactory.decodeFile(file.absolutePath)
                        if (decoded != null) {
                            useBufferA = !useBufferA
                            val canvasBitmap = if (useBufferA) bufferA else bufferB
                            val canvas = android.graphics.Canvas(canvasBitmap)
                            canvas.drawBitmap(decoded, null, android.graphics.Rect(0, 0, targetW, targetH), null)
                            decoded.recycle()
                        }
                    } catch (e: Exception) {
                        android.util.Log.w("CollageRecord", "Decode frame error: ${e.message}")
                    }
                }
                return if (useBufferA) bufferA else bufferB
            }
        }

        val cleanup = {
            recordingOverlay.recycleBuffers()
            try { tempDir.deleteRecursively() } catch (_: Exception) {}
        }

        val listener = object : Transformer.Listener {
            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                cleanup()
                android.util.Log.d("CollageRecord", "Screen recorded collage transform completed: $outputPath")
                // Generate companion thumbnail
                try {
                    val retriever = MediaMetadataRetriever()
                    val fis = FileInputStream(outputFile)
                    retriever.setDataSource(fis.fd)
                    fis.close()
                    val frame = retriever.getFrameAtTime(100000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                        ?: retriever.frameAtTime
                    if (frame != null) {
                        val thumbPath = outputPath.substringBeforeLast('.') + "_thumb.jpg"
                        val fos = FileOutputStream(File(thumbPath))
                        frame.compress(Bitmap.CompressFormat.JPEG, 85, fos)
                        fos.flush()
                        fos.close()
                    }
                    retriever.release()
                } catch (e: Exception) {
                    android.util.Log.e("CollageRecord", "Thumbnail error", e)
                }

                runOnUiThread {
                    methodResult.success(outputPath)
                }
            }

            override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                cleanup()
                android.util.Log.e("CollageRecord", "Transformer export error", exportException)
                runOnUiThread {
                    methodResult.error("TRANSFORM_ERROR", exportException.message, null)
                }
            }
        }

        runOnUiThread {
            try {
                val transformer = Transformer.Builder(applicationContext)
                    .setVideoMimeType(MimeTypes.VIDEO_H264)
                    .addListener(listener)
                    .build()

                val mediaItem = MediaItem.Builder()
                    .setUri(Uri.fromFile(audioFile))
                    .setClippingConfiguration(
                        MediaItem.ClippingConfiguration.Builder()
                            .setEndPositionUs(durationMs * 1000L)
                            .build()
                    )
                    .build()

                val effectsList = mutableListOf<Effect>()
                effectsList.add(Presentation.createForWidthAndHeight(targetW, targetH, Presentation.LAYOUT_SCALE_TO_FIT))
                effectsList.add(OverlayEffect(ImmutableList.of<TextureOverlay>(recordingOverlay)))

                val editedMediaItem = EditedMediaItem.Builder(mediaItem)
                    .setEffects(Effects(listOf(), effectsList))
                    .build()

                transformer.start(editedMediaItem, outputPath)
            } catch (e: Exception) {
                cleanup()
                android.util.Log.e("CollageRecord", "Failed to start transformer", e)
                methodResult.error("EXCEPTION", e.message, null)
            }
        }
    }

    private fun extractVideoFrames(
        videoFile: File,
        targetDurationMs: Long,
        targetW: Int,
        targetH: Int,
        targetFps: Int = 12
    ): List<Bitmap> {
        val frames = mutableListOf<Bitmap>()
        var r: MediaMetadataRetriever? = null
        var fis: FileInputStream? = null

        try {
            fis = FileInputStream(videoFile)
            r = MediaMetadataRetriever()
            r.setDataSource(fis.fd, 0, videoFile.length())

            val dur = (if (targetDurationMs > 0) targetDurationMs else 5000L).coerceAtLeast(1000L)
            val totalSteps = ((dur / 1000f) * targetFps).toInt().coerceIn(6, 72)
            val stepUs = (dur * 1000L) / totalSteps
            val scaledW = targetW.coerceIn(180, 540)
            val scaledH = targetH.coerceIn(180, 720)

            for (i in 0 until totalSteps) {
                val tUs = i * stepUs
                var bm: Bitmap? = null

                // 1. Try getScaledFrameAtTime with OPTION_CLOSEST (API 27+)
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
                    try {
                        bm = r.getScaledFrameAtTime(tUs, MediaMetadataRetriever.OPTION_CLOSEST, scaledW, scaledH)
                    } catch (_: Exception) {}
                }

                // 2. Try getFrameAtIndex (API 28+)
                if (bm == null && android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
                    try {
                        bm = r.getFrameAtIndex(i)
                    } catch (_: Exception) {}
                }

                // 3. Try getFrameAtTime with OPTION_CLOSEST
                if (bm == null) {
                    try {
                        bm = r.getFrameAtTime(tUs, MediaMetadataRetriever.OPTION_CLOSEST)
                    } catch (_: Exception) {}
                }

                // 4. Fallback to OPTION_CLOSEST_SYNC if non-keyframe seeking failed
                if (bm == null) {
                    try {
                        bm = r.getFrameAtTime(tUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    } catch (_: Exception) {}
                }

                if (bm != null) {
                    val finalBm = if (bm.width > scaledW * 1.25f || bm.height > scaledH * 1.25f) {
                        val s = Bitmap.createScaledBitmap(bm, scaledW, scaledH, true)
                        if (s != bm) bm.recycle()
                        s
                    } else {
                        bm
                    }
                    frames.add(finalBm)
                } else if (frames.isNotEmpty()) {
                    frames.add(frames.last())
                }
            }
        } catch (e: Exception) {
            android.util.Log.w("CollageVideo", "Frame extraction error for ${videoFile.name}: ${e.message}")
        } finally {
            try { r?.release() } catch (_: Exception) {}
            try { fis?.close() } catch (_: Exception) {}
        }

        android.util.Log.d("CollageVideo", "Extracted ${frames.size} moving frames for ${videoFile.name}")
        return frames
    }

    private fun getUltraWideCameraInfo(): Map<String, Any> {
        val manager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
        var logicalZoomCameraId = ""
        var bestMinZoomRatio = 1.0

        data class BackLensCandidate(
            val id: String,
            val equivFocalMm: Double
        )

        val candidates = mutableListOf<BackLensCandidate>()

        for (id in manager.cameraIdList) {
            val chars = try {
                manager.getCameraCharacteristics(id)
            } catch (_: Exception) {
                continue
            }

            val facing = chars.get(CameraCharacteristics.LENS_FACING) ?: continue
            if (facing != CameraCharacteristics.LENS_FACING_BACK) continue

            val capabilities = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: intArrayOf()
            if (!capabilities.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE)) {
                continue
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val zoomRange = chars.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)
                if (zoomRange != null) {
                    val lower = zoomRange.lower.toDouble()
                    if (lower in 0.3..0.95 && lower < bestMinZoomRatio) {
                        bestMinZoomRatio = lower
                        logicalZoomCameraId = id
                    }
                }
            }

            val focalLengths = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
            val sensorSize = chars.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
            if (focalLengths != null && focalLengths.isNotEmpty() && sensorSize != null && sensorSize.width > 0f) {
                val focal = focalLengths[0].toDouble()
                // 35mm full-frame equivalent focal length (based on 36mm width)
                val equivFocal = focal * (36.0 / sensorSize.width.toDouble())
                if (equivFocal in 8.0..100.0) {
                    candidates.add(BackLensCandidate(id, equivFocal))
                }
            }
        }

        val primaryCandidate = candidates.firstOrNull()
        val primaryId = if (logicalZoomCameraId.isNotEmpty()) {
            logicalZoomCameraId
        } else {
            primaryCandidate?.id ?: ""
        }

        var ultraWideId = ""
        var ultraWideFactor = 1.0

        if (bestMinZoomRatio < 0.95) {
            // Round to clean 0.1 step (typically 0.5 or 0.6)
            ultraWideFactor = kotlin.math.round(bestMinZoomRatio * 10.0) / 10.0
        } else if (primaryCandidate != null && candidates.size > 1) {
            val widest = candidates.minByOrNull { it.equivFocalMm }
            if (widest != null && widest.id != primaryCandidate.id) {
                val ratio = widest.equivFocalMm / primaryCandidate.equivFocalMm
                // Genuine ultra-wide lens has significantly wider FOV (~0.5x–0.72x focal length)
                if (ratio <= 0.75) {
                    ultraWideId = widest.id
                    val rawFactor = (kotlin.math.round(ratio * 10.0) / 10.0).coerceIn(0.5, 0.7)
                    ultraWideFactor = rawFactor
                }
            }
        }

        return mapOf(
            "hasLogicalZoomOut" to (bestMinZoomRatio < 0.95),
            "minZoomRatio" to (if (bestMinZoomRatio < 0.95) ultraWideFactor else 1.0),
            "primaryCameraId" to primaryId,
            "ultraWideCameraId" to ultraWideId,
            "ultraWideZoomFactor" to ultraWideFactor
        )
    }
}
