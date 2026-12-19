import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:easy_localization/easy_localization.dart' as easy;

/// Central service for locale-aware date/number formatting.
/// Call [LocaleService.currentLocaleCode] anywhere (without BuildContext)
/// using the globally-tracked locale, or use the BuildContext-aware helpers.
class LocaleService {
  LocaleService._();

  /// Reactive notifier so non-widget code can read the current locale string
  /// (e.g. 'id_ID', 'en_US', 'zh_CN').
  static final ValueNotifier<String> localeNotifier =
      ValueNotifier<String>('id_ID');

  /// Map from EasyLocalization Locale languageCode → intl locale code.
  static const Map<String, String> _intlLocaleMap = {
    'id': 'id_ID',
    'en': 'en_US',
    'zh': 'zh_CN',
  };

  /// Map from EasyLocalization Locale languageCode → display name.
  static const Map<String, String> displayNames = {
    'id': 'Bahasa Indonesia',
    'en': 'English',
    'zh': '简体中文',
  };

  /// Update the tracked locale from [context.locale] – call this in
  /// each screen's build() when a BuildContext is available.
  static void update(Locale locale) {
    final code = _intlLocaleMap[locale.languageCode] ?? 'id_ID';
    if (localeNotifier.value != code) {
      localeNotifier.value = code;
    }
  }

  /// Returns the intl locale code (e.g. 'id_ID') for the current locale.
  static String get currentLocaleCode => localeNotifier.value;

  /// Returns only the languageCode part ('id', 'en', 'zh').
  static String get languageCode => localeNotifier.value.split('_').first;

  // ─── Convenience formatters ────────────────────────────────────────────────

  /// Full day name in the current locale, e.g. 'Senin', 'Monday', '星期一'.
  static String dayName(DateTime dt) =>
      DateFormat('EEEE', currentLocaleCode).format(dt);

  /// Short day name, e.g. 'Sen', 'Mon'.
  static String dayNameShort(DateTime dt) =>
      DateFormat('EEE', currentLocaleCode).format(dt);

  /// Full date, e.g. 'Senin, 11 Oktober 2026'.
  static String fullDate(DateTime dt) =>
      DateFormat('EEEE, dd MMMM yyyy', currentLocaleCode).format(dt);

  /// Medium date, e.g. '11 Oktober 2026'.
  static String mediumDate(DateTime dt) =>
      DateFormat('dd MMMM yyyy', currentLocaleCode).format(dt);

  /// Short date, e.g. '11/10/2026'.
  static String shortDate(DateTime dt) =>
      DateFormat('dd/MM/yyyy').format(dt);

  /// Time, e.g. '07:14'.
  static String time(DateTime dt) =>
      DateFormat('HH:mm').format(dt);

  /// Date + time for gallery, e.g. '11/10 07:14'.
  static String galleryDateTime(DateTime dt) =>
      DateFormat('dd/MM HH:mm').format(dt);

  /// Timestamp for file names, e.g. '20261011_0714'.
  static String fileTimestamp(DateTime dt) =>
      DateFormat('yyyyMMdd_HHmm').format(dt);

  /// Full timestamp for file names, e.g. '20261011_071439'.
  static String fileTimestampFull(DateTime dt) =>
      DateFormat('yyyyMMdd_HHmmss').format(dt);

  /// Formatted total photos label depending on current language
  static String totalPhotos(int count) {
    switch (languageCode) {
      case 'zh':
        return '共 $count 张照片';
      case 'en':
        return count == 1 ? 'Total: 1 Photo' : 'Total: $count Photos';
      case 'id':
      default:
        return 'Total: $count Foto';
    }
  }

  // ─── Fallback in-memory translations ───────────────────────────────────────
  static final Map<String, Map<String, String>> _fallbackTranslations = {
    'id': {
      'camera.watermark_settings': 'Pengaturan Watermark',
      'camera.show_watermark': 'Tampilkan Watermark',
      'camera.watermark_on': 'Watermark Diaktifkan 🏷️',
      'camera.watermark_off': 'Watermark Dimatikan 🚫',
      'camera.switch_video': 'Beralih ke Mode Video 🎥',
      'camera.switch_photo': 'Beralih ke Mode Foto 📸',
      'camera.recording_started': 'Perekaman Video Dimulai 🎥',
      'camera.recording_saved': 'Video berhasil disimpan ke Galeri 🎥',
      'camera.recording_failed': 'Gagal merekam video',
      'camera.capture_failed': 'Gagal mengambil foto',
      'camera.logo_standard': 'Logo HDL 1',
      'camera.logo_hi': 'Logo HDL 2',
      'camera.logo_none': 'Tanpa Logo',
      'camera.logo_panda': 'Panda 1',
      'camera.logo_panda2': 'Panda 2',
      'camera.detecting_gps': 'Mendeteksi GPS akurat...',
      'camera.mode_watermark_on': 'PILIH LOGO',
      'camera.mode_watermark_off': 'PILIH LOGO',
      'camera.mode_collage': 'KOLASE',
      'camera.mode_template': 'TEMPLATE',
      'camera.btn_switch_camera': 'Ganti Kamera',
      'collage.settings': 'Pengaturan Kolase',
      'collage.logo_standard': 'Logo HDL 1',
      'collage.logo_hi': 'Logo HDL 2',
      'collage.panda_1': 'Panda 1',
      'collage.panda_2': 'Panda 2',
      'collage.col_1_short': '1 Kolom',
      'collage.col_2_short': '2 Kolom',
      'collage.col_3_short': '3 Kolom',
      'collage.col_4_short': '4 Kolom',
      'collage.col_1_title': '1 Kolom Memanjang',
      'collage.col_2_title': '2 Kolom Memanjang',
      'collage.col_3_title': '3 Kolom Memanjang',
      'collage.col_4_title': '4 Kolom Memanjang',
      'collage.col_1_desc': 'Menyusun foto 1 per 1 secara vertikal memanjang kebawah.',
      'collage.col_2_desc': 'Menyusun foto 2 kolom simetris memanjang kebawah.',
      'collage.col_3_desc': 'Menyusun foto 3 kolom padat memanjang kebawah.',
      'collage.col_4_desc': 'Menyusun foto 4 kolom ekstra padat memanjang kebawah.',
      'collage.total_photos': 'Total: {count} Foto',
      'collage.show_title': 'Judul',
      'collage.show_subtitle': 'Sub Judul',
      'collage.show_description': 'Deskripsi',
      'collage.logo_label': 'Gaya Logo:',
      'collage.saved_success_title': 'Kolase Berhasil Disimpan!',
      'collage.saved_success_desc': 'Foto kolase dengan {count} gambar telah sukses disimpan ke Galeri HP dan memori aplikasi.',
      'collage.view_image': 'LIHAT GAMBAR',
      'collage.view_video': 'LIHAT VIDEO',
      'collage.to_gallery': 'KE GALERI',
      'template.title': 'Template Kolase Foto',
      'template.settings': 'Pengaturan Template',
      'template.type_label': 'Tipe Template:',
      'template.type_ba': 'Before After',
      'template.type_rw': 'Salah - Benar',
      'template.logo_label': 'Gaya Logo:',
      'template.size_label': 'Ukuran Foto:',
      'template.show_title': 'Judul',
      'template.show_subtitle': 'Sub Judul',
      'template.show_description': 'Deskripsi',
      'template.label_before': 'SEBELUM',
      'template.label_process': 'PROSES',
      'template.label_after': 'SESUDAH',
      'template.label_wrong': 'SALAH',
      'template.label_correct': 'BENAR',
      'template.add_note': 'Tambah Catatan Baris {n}',
      'template.note_title': 'Catatan Baris {n}',
      'template.note_desc': 'Tambahkan catatan untuk foto pada baris ke-{n} (dapat dikosongkan jika tidak diperlukan):',
      'template.delete_note': 'Hapus Catatan',
      'template.save_note': 'Simpan',
      'template.save_crop': 'SIMPAN CROP',
      'template.crop_cancel': 'BATAL',
      'template.export_failed': 'Gagal membuat template foto. Silakan coba lagi.',
      'template.visibility_title': 'Pengaturan Visibilitas Teks',
      'common.total': 'Total',
      'common.save': 'Simpan',
      'common.cancel': 'Batal',
      'common.close': 'Tutup',
      'common.camera': 'Kamera',
      'common.gallery': 'Galeri',
      'common.add_photo': 'Tambah Foto',
      'common.source_photo': 'Pilih Sumber Foto',
      'common.loading_image': 'Gambar sedang dimuat, silakan coba sebentar lagi.',
      'gallery.import_media': 'Impor Media',
      'gallery.import_media_short': 'Impor Media',
      'gallery.import_dialog_title': 'Ambil dari Galeri HP',
      'gallery.import_dialog_desc': 'Pilih foto atau video dari galeri HP untuk ditambahkan ke HDL-CAM',
      'gallery.import_media_all': 'Pilih Foto & Video Sekaligus',
      'gallery.import_media_all_desc': 'Pilih campuran foto dan video dari galeri',
      'gallery.import_photos_only': 'Pilih Foto Saja',
      'gallery.import_photos_only_desc': 'Pilih satu atau beberapa foto dari galeri',
      'gallery.import_videos_only': 'Pilih Video Saja',
      'gallery.import_videos_only_desc': 'Pilih file video dari galeri HP',
      'gallery.importing_media': 'Mengimpor media ke galeri HDL-CAM...',
      'gallery.import_success': '{count} media berhasil ditambahkan dan ditandai',
      'gallery.import_failed': 'Gagal mengimpor media: {error}',
      'camera.filter_original': 'Asli',
      'camera.filter_beauty': 'Beauty',
      'camera.filter_warm': 'Hangat',
      'camera.filter_vivid': 'Vivid',
      'camera.filter_cinematic': 'Sinematik',
      'camera.filter_clear': 'Cerah & Jernih',
      'camera.zoom_limit_notice': 'Zoom dibatasi hingga {max}x untuk menjaga ketajaman pratinjau kamera.',
      'camera.flash_not_ready': 'Kamera belum siap',
      'camera.flash_front_unavailable': 'Kamera depan tidak memiliki lampu kilat',
      'camera.settings_time_location_title': 'Pengaturan Jam, Tanggal & Lokasi',
      'camera.settings_time_location_desc': 'Sesuaikan ukuran serta posisi jam, tanggal, dan lokasi bersamaan',
      'camera.settings_time_location_size': 'Ukuran Jam, Tanggal & Lokasi',
      'camera.settings_horizontal': 'Jarak Kiri / Kanan',
      'camera.settings_vertical': 'Jarak Atas / Bawah',
      'camera.done_save': 'Selesai & Simpan',
      'camera.reset': 'Reset',
      'camera.logo_scale': 'Ukuran Logo',
      'camera.adjust_logo_menu_title': 'Atur Ukuran & Posisi Logo',
      'camera.adjust_logo_menu_desc': 'Sesuaikan skala (%) dan geser posisi',
      'camera.mode_store_active': 'Mode: HDL-STORE (Aktif)',
      'camera.mode_general_neutral': 'Mode: GENERAL (Netral)',
      'camera.tap_switch_general': 'Ketuk untuk beralih ke Mode Umum (General)',
      'camera.tap_activate_hdl': 'Ketuk untuk aktivasi HDL-STORE',
      'camera.preparing_camera': 'Menyiapkan kamera...',
      'camera.tap_to_open_camera': 'Ketuk untuk membuka kamera',
      'camera.tooltip_flash': 'Lampu Kilat',
      'camera.tooltip_brightness': 'Kecerahan Kamera',
      'camera.tooltip_filter': 'Filter Efek & Cantik',
      'store_activation.config_title': 'Konfigurasi Awal Aplikasi',
      'store_activation.config_desc': 'Pilih mode penggunaan aplikasi sebelum memulai dokumentasi foto dan video.',
      'store_activation.select_mode': 'PILIH MODE PENGGUNAAN',
      'store_activation.mode_general': 'GENERAL',
      'store_activation.mode_hdl_store': 'HDL-STORE',
      'store_activation.badge_standard': 'STANDAR',
      'store_activation.badge_store': 'TOKO',
      'store_activation.general_title': 'Mode Umum (Tanpa Unduhan)',
      'store_activation.general_desc': 'Gunakan aplikasi secara mandiri dengan logo dan template bawaan. Anda dapat langsung menggunakan kamera tanpa mengunduh aset dari server.',
      'store_activation.btn_enter_general': 'Masuk Mode Umum',
      'store_activation.hdl_title': 'Mode Toko Resmi HDL',
      'store_activation.hdl_desc': 'Unduh logo resmi HDL, Hi logo, maskot panda, dan splash screen eksklusif langsung dari server pusat.',
      'store_activation.password_label': 'KATA SANDI OTORISASI TOKO',
      'store_activation.password_hint': 'Masukkan kata sandi otorisasi...',
      'store_activation.btn_verify_download': 'Verifikasi & Unduh Aset',
      'store_activation.once_notice': 'Halaman ini hanya muncul sekali saat pertama kali diinstal',
      'store_activation.verifying': 'Memverifikasi kredensial otorisasi...',
      'store_activation.success_applied': 'Aktivasi berhasil! Aset resmi telah terpasang.',
      'store_activation.invalid_password': 'Kata sandi otorisasi tidak valid.',
      'store_activation.enter_password_first': 'Silakan masukkan kata sandi terlebih dahulu',
      'store_activation.download_failed': 'Gagal mengunduh aset. Periksa koneksi internet Anda lalu coba lagi.',
      'gallery.processing': 'Memproses...',
      'gallery.edit_btn': 'Edit',
    },
    'en': {
      'camera.watermark_settings': 'Watermark Settings',
      'camera.show_watermark': 'Show Watermark',
      'camera.watermark_on': 'Watermark Enabled 🏷️',
      'camera.watermark_off': 'Watermark Disabled 🚫',
      'camera.switch_video': 'Switch to Video Mode 🎥',
      'camera.switch_photo': 'Switch to Photo Mode 📸',
      'camera.recording_started': 'Video Recording Started 🎥',
      'camera.recording_saved': 'Video successfully saved to Gallery 🎥',
      'camera.recording_failed': 'Failed to record video',
      'camera.capture_failed': 'Failed to take photo',
      'camera.logo_standard': 'Logo HDL 1',
      'camera.logo_hi': 'Logo HDL 2',
      'camera.logo_none': 'No Logo',
      'camera.logo_panda': 'Panda 1',
      'camera.logo_panda2': 'Panda 2',
      'camera.detecting_gps': 'Detecting accurate GPS...',
      'camera.mode_watermark_on': 'SELECT LOGO',
      'camera.mode_watermark_off': 'SELECT LOGO',
      'camera.mode_collage': 'COLLAGE',
      'camera.mode_template': 'TEMPLATE',
      'camera.btn_switch_camera': 'Switch Camera',
      'collage.settings': 'Collage Settings',
      'collage.logo_standard': 'Logo HDL 1',
      'collage.logo_hi': 'Logo HDL 2',
      'collage.panda_1': 'Panda 1',
      'collage.panda_2': 'Panda 2',
      'collage.col_1_short': '1 Column',
      'collage.col_2_short': '2 Columns',
      'collage.col_3_short': '3 Columns',
      'collage.col_4_short': '4 Columns',
      'collage.col_1_title': '1 Column Vertical',
      'collage.col_2_title': '2 Columns Vertical',
      'collage.col_3_title': '3 Columns Vertical',
      'collage.col_4_title': '4 Columns Vertical',
      'collage.col_1_desc': 'Arranges photos 1 by 1 vertically downwards.',
      'collage.col_2_desc': 'Arranges photos in 2 symmetrical columns vertically downwards.',
      'collage.col_3_desc': 'Arranges photos in 3 compact columns vertically downwards.',
      'collage.col_4_desc': 'Arranges photos in 4 extra compact columns vertically downwards.',
      'collage.total_photos': 'Total: {count} Photos',
      'collage.show_title': 'Title',
      'collage.show_subtitle': 'Subtitle',
      'collage.show_description': 'Description',
      'collage.logo_label': 'Logo Style:',
      'collage.saved_success_title': 'Collage Successfully Saved!',
      'collage.saved_success_desc': 'Collage with {count} photos was successfully saved to Device Gallery and app storage.',
      'collage.view_image': 'VIEW IMAGE',
      'collage.view_video': 'VIEW VIDEO',
      'collage.to_gallery': 'TO GALLERY',
      'template.title': 'Photo Template',
      'template.settings': 'Template Settings',
      'template.type_label': 'Template Type:',
      'template.type_ba': 'Before After',
      'template.type_rw': 'Wrong - Right',
      'template.logo_label': 'Logo Style:',
      'template.size_label': 'Photo Size:',
      'template.show_title': 'Title',
      'template.show_subtitle': 'Subtitle',
      'template.show_description': 'Description',
      'template.label_before': 'BEFORE',
      'template.label_process': 'PROCESS',
      'template.label_after': 'AFTER',
      'template.label_wrong': 'WRONG',
      'template.label_correct': 'CORRECT',
      'template.add_note': 'Add Note Row {n}',
      'template.note_title': 'Row {n} Note',
      'template.note_desc': 'Add a note for photos in row {n} (can be left empty):',
      'template.delete_note': 'Remove Note',
      'template.save_note': 'Save',
      'template.save_crop': 'SAVE CROP',
      'template.crop_cancel': 'CANCEL',
      'template.export_failed': 'Failed to create template photo. Please try again.',
      'template.visibility_title': 'Text Visibility Settings',
      'common.total': 'Total',
      'common.save': 'Save',
      'common.cancel': 'Cancel',
      'common.close': 'Close',
      'common.camera': 'Camera',
      'common.gallery': 'Gallery',
      'common.add_photo': 'Add Photo',
      'common.source_photo': 'Select Photo Source',
      'common.loading_image': 'Image is loading, please wait a moment.',
      'gallery.import_media': 'Import Media',
      'gallery.import_media_short': 'Import Media',
      'gallery.import_dialog_title': 'Import from Device Gallery',
      'gallery.import_dialog_desc': 'Select photos or videos from your phone to add to HDL-CAM',
      'gallery.import_media_all': 'Select Photos & Videos',
      'gallery.import_media_all_desc': 'Select both photos and videos simultaneously from gallery',
      'gallery.import_photos_only': 'Photos Only',
      'gallery.import_photos_only_desc': 'Select one or more photos from gallery',
      'gallery.import_videos_only': 'Videos Only',
      'gallery.import_videos_only_desc': 'Select video files from gallery',
      'gallery.importing_media': 'Importing media to HDL-CAM gallery...',
      'gallery.import_success': '{count} media successfully imported and marked',
      'gallery.import_failed': 'Failed to import media: {error}',
      'camera.filter_original': 'Original',
      'camera.filter_beauty': 'Beauty',
      'camera.filter_warm': 'Warm',
      'camera.filter_vivid': 'Vivid',
      'camera.filter_cinematic': 'Cinematic',
      'camera.filter_clear': 'Bright & Clear',
      'camera.zoom_limit_notice': 'Zoom limited to {max}x to maintain crisp camera preview.',
      'camera.flash_not_ready': 'Camera not ready',
      'camera.flash_front_unavailable': 'Front camera does not have a flash',
      'camera.settings_time_location_title': 'Time, Date & Location Settings',
      'camera.settings_time_location_desc': 'Adjust size and position of time, date, and location simultaneously',
      'camera.settings_time_location_size': 'Time, Date & Location Size',
      'camera.settings_horizontal': 'Left / Right Position',
      'camera.settings_vertical': 'Up / Down Position',
      'camera.done_save': 'Done & Save',
      'camera.reset': 'Reset',
      'camera.logo_scale': 'Logo Size',
      'camera.adjust_logo_menu_title': 'Adjust Logo Size & Position',
      'camera.adjust_logo_menu_desc': 'Customize scale (%) and adjust position',
      'camera.mode_store_active': 'Mode: HDL-STORE (Active)',
      'camera.mode_general_neutral': 'Mode: GENERAL (Neutral)',
      'camera.tap_switch_general': 'Tap to switch to General Mode',
      'camera.tap_activate_hdl': 'Tap to activate HDL-STORE',
      'camera.preparing_camera': 'Preparing camera...',
      'camera.tap_to_open_camera': 'Tap to open camera',
      'camera.tooltip_flash': 'Flash',
      'camera.tooltip_brightness': 'Camera Brightness',
      'camera.tooltip_filter': 'Effects & Beauty Filter',
      'store_activation.config_title': 'Initial App Configuration',
      'store_activation.config_desc': 'Choose application mode before starting photo and video documentation.',
      'store_activation.select_mode': 'SELECT USAGE MODE',
      'store_activation.mode_general': 'GENERAL',
      'store_activation.mode_hdl_store': 'HDL-STORE',
      'store_activation.badge_standard': 'STANDARD',
      'store_activation.badge_store': 'STORE',
      'store_activation.general_title': 'General Mode (No Download)',
      'store_activation.general_desc': 'Use the app independently with built-in logos and templates. You can use the camera immediately without downloading assets from the server.',
      'store_activation.btn_enter_general': 'Enter General Mode',
      'store_activation.hdl_title': 'Official HDL Store Mode',
      'store_activation.hdl_desc': 'Download official HDL logos, Hi logo, panda mascots, and exclusive splash screen directly from the central server.',
      'store_activation.password_label': 'STORE AUTHORIZATION PASSWORD',
      'store_activation.password_hint': 'Enter authorization password...',
      'store_activation.btn_verify_download': 'Verify & Download Assets',
      'store_activation.once_notice': 'This page only appears once upon initial installation',
      'store_activation.verifying': 'Verifying authorization credentials...',
      'store_activation.success_applied': 'Activation successful! Official assets are installed.',
      'store_activation.invalid_password': 'Invalid authorization password.',
      'store_activation.enter_password_first': 'Please enter the password first',
      'store_activation.download_failed': 'Failed to download assets. Please check your internet connection and try again.',
      'gallery.processing': 'Processing...',
      'gallery.edit_btn': 'Edit',
    },
    'zh': {
      'camera.watermark_settings': '水印设置',
      'camera.show_watermark': '显示水印',
      'camera.watermark_on': '水印已开启 🏷️',
      'camera.watermark_off': '水印已关闭 🚫',
      'camera.switch_video': '切换到录像模式 🎥',
      'camera.switch_photo': '切换到拍照模式 📸',
      'camera.recording_started': '开始录制视频 🎥',
      'camera.recording_saved': '视频已成功保存到相册 🎥',
      'camera.recording_failed': '录制视频失败',
      'camera.capture_failed': '拍照失败',
      'camera.logo_standard': 'Logo HDL 1',
      'camera.logo_hi': 'Logo HDL 2',
      'camera.logo_none': '无徽标',
      'camera.logo_panda': '熊猫 1',
      'camera.logo_panda2': '熊猫 2',
      'camera.detecting_gps': '正在获取精确的GPS定位...',
      'camera.mode_watermark_on': '选择LOGO',
      'camera.mode_watermark_off': '选择LOGO',
      'camera.mode_collage': '拼图',
      'camera.mode_template': '模板',
      'camera.btn_switch_camera': '切换摄像头',
      'collage.settings': '拼图设置',
      'collage.logo_standard': 'Logo HDL 1',
      'collage.logo_hi': 'Logo HDL 2',
      'collage.panda_1': '熊猫 1',
      'collage.panda_2': '熊猫 2',
      'collage.col_1_short': '1 列',
      'collage.col_2_short': '2 列',
      'collage.col_3_short': '3 列',
      'collage.col_4_short': '4 列',
      'collage.col_1_title': '单列纵向',
      'collage.col_2_title': '双列纵向',
      'collage.col_3_title': '三列纵向',
      'collage.col_4_title': '四列纵向',
      'collage.col_1_desc': '逐张向下纵向排列照片。',
      'collage.col_2_desc': '以双列对称形式向下纵向排列照片。',
      'collage.col_3_desc': '以三列紧凑形式向下纵向排列照片。',
      'collage.col_4_desc': '以四列超紧凑形式向下纵向排列照片。',
      'collage.total_photos': '总计: {count} 张照片',
      'collage.show_title': '标题',
      'collage.show_subtitle': '副标题',
      'collage.show_description': '描述',
      'collage.logo_label': '徽标样式：',
      'collage.saved_success_title': '拼图保存成功！',
      'collage.saved_success_desc': '包含 {count} 张照片的拼图已成功保存到手机相册和应用存储中。',
      'collage.view_image': '查看图片',
      'collage.view_video': '观看视频',
      'collage.to_gallery': '前往相册',
      'template.title': '照片模板',
      'template.settings': '模板设置',
      'template.type_label': '模板类型：',
      'template.type_ba': '前后对比',
      'template.type_rw': '错误 - 正确',
      'template.logo_label': '徽标样式：',
      'template.size_label': '照片尺寸：',
      'template.show_title': '标题',
      'template.show_subtitle': '副标题',
      'template.show_description': '描述',
      'template.label_before': '之前',
      'template.label_process': '过程',
      'template.label_after': '之后',
      'template.label_wrong': '错误',
      'template.label_correct': '正确',
      'template.add_note': '添加第 {n} 行备注',
      'template.note_title': '第 {n} 行备注',
      'template.note_desc': '为第 {n} 行照片添加备注（可留空）：',
      'template.delete_note': '删除备注',
      'template.save_note': '保存',
      'template.save_crop': '保存裁剪',
      'template.crop_cancel': '取消',
      'template.export_failed': '创建模板照片失败，请重试。',
      'template.visibility_title': '文字可见性设置',
      'common.total': '总计',
      'common.save': '保存',
      'common.cancel': '取消',
      'common.close': '关闭',
      'common.camera': '相机',
      'common.gallery': '相册',
      'common.add_photo': '添加照片',
      'common.source_photo': '选择照片来源',
      'common.loading_image': '图片正在加载中，请稍候。',
      'gallery.import_media': '导入媒体',
      'gallery.import_media_short': '导入媒体',
      'gallery.import_dialog_title': '从本地相册导入',
      'gallery.import_dialog_desc': '从手机相册中选择照片或视频添加到 HDL-CAM',
      'gallery.import_media_all': '同时选择照片和视频',
      'gallery.import_media_all_desc': '从手机相册混合选择多张照片与视频',
      'gallery.import_photos_only': '仅选择照片',
      'gallery.import_photos_only_desc': '从手机相册中选择一张或多张照片',
      'gallery.import_videos_only': '仅选择视频',
      'gallery.import_videos_only_desc': '从手机相册中选择视频文件',
      'gallery.importing_media': '正在导入媒体到 HDL-CAM 相册...',
      'gallery.import_success': '已成功导入并标记 {count} 个媒体',
      'gallery.import_failed': '导入媒体失败: {error}',
      'camera.filter_original': '原图',
      'camera.filter_beauty': '美颜',
      'camera.filter_warm': '暖色',
      'camera.filter_vivid': '鲜明',
      'camera.filter_cinematic': '电影',
      'camera.filter_clear': '明亮清晰',
      'camera.zoom_limit_notice': '变焦限制在 {max}x 以保持清晰预览。',
      'camera.flash_not_ready': '相机未就绪',
      'camera.flash_front_unavailable': '前置摄像头不支持闪光灯',
      'camera.settings_time_location_title': '时间、日期与位置设置',
      'camera.settings_time_location_desc': '同时调整时间、日期和位置水印的大小与位置',
      'camera.settings_time_location_size': '时间、日期与位置大小',
      'camera.settings_horizontal': '左右位置',
      'camera.settings_vertical': '上下位置',
      'camera.done_save': '完成并保存',
      'camera.reset': '重置',
      'camera.logo_scale': 'Logo 大小',
      'camera.adjust_logo_menu_title': '调整LOGO大小与位置',
      'camera.adjust_logo_menu_desc': '调整缩放比例 (%) 及微调位置',
      'camera.mode_store_active': '模式：HDL 门店（已激活）',
      'camera.mode_general_neutral': '模式：通用（标准）',
      'camera.tap_switch_general': '点击切换至通用模式',
      'camera.tap_activate_hdl': '点击激活 HDL 门店模式',
      'camera.preparing_camera': '正在准备相机...',
      'camera.tap_to_open_camera': '点击打开相机',
      'camera.tooltip_flash': '闪光灯',
      'camera.tooltip_brightness': '相机亮度',
      'camera.tooltip_filter': '滤镜与美颜',
      'store_activation.config_title': '应用初始配置',
      'store_activation.config_desc': '在开始照片和视频记录之前选择应用模式。',
      'store_activation.select_mode': '选择使用模式',
      'store_activation.mode_general': '通用模式',
      'store_activation.mode_hdl_store': 'HDL 门店模式',
      'badge_standard': '标准',
      'badge_store': '门店',
      'store_activation.badge_standard': '标准',
      'store_activation.badge_store': '门店',
      'store_activation.general_title': '通用模式（无需下载）',
      'store_activation.general_desc': '使用内置图标和模板独立运行应用。无需从服务器下载资产，即可立即开始使用相机。',
      'store_activation.btn_enter_general': '进入通用模式',
      'store_activation.hdl_title': 'HDL官方门店模式',
      'store_activation.hdl_desc': '直接从中央服务器下载官方HDL Logo、Hi标志、熊猫吉祥物和专属启动画面。',
      'store_activation.password_label': '门店授权密码',
      'store_activation.password_hint': '输入授权密码...',
      'store_activation.btn_verify_download': '验证并下载资产',
      'store_activation.once_notice': '此页面仅在首次安装时出现一次',
      'store_activation.verifying': '正在验证授权凭据...',
      'store_activation.success_applied': '激活成功！官方资产已安装并生效。',
      'store_activation.invalid_password': '授权密码无效。',
      'store_activation.enter_password_first': '请先输入密码',
      'store_activation.download_failed': '下载资产失败，请检查网络连接后重试。',
      'gallery.processing': '处理中...',
      'gallery.edit_btn': '编辑',
    },
  };

  /// Translate key with bulletproof fallback so code keys never leak into the UI
  static String tr(String key, {Map<String, String>? namedArgs, String? fallback}) {
    final lang = languageCode;
    String? text = _fallbackTranslations[lang]?[key] ??
        _fallbackTranslations['id']?[key] ??
        fallback;
    
    if (text != null) {
      if (namedArgs != null) {
        namedArgs.forEach((k, v) {
          text = text!.replaceAll('{$k}', v);
        });
      }
      return text!;
    }
    return key;
  }
}

extension SafeTranslation on String {
  /// Always safe translation: if easy_localization has the translation, use it.
  /// If it returns raw key or has not yet reloaded the asset bundle,
  /// fallback to in-memory dictionary so raw code keys like 'collage.panda_1' never appear.
  String trSafe({Map<String, String>? namedArgs, String? fallback}) {
    try {
      final easyVal = easy.tr(this, namedArgs: namedArgs);
      if (easyVal != this && !easyVal.contains(this)) {
        return easyVal;
      }
    } catch (_) {}
    return LocaleService.tr(this, namedArgs: namedArgs, fallback: fallback);
  }
}
