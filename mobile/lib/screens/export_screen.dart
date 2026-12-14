import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../models/template.dart';
import '../services/api_service.dart';
import '../services/local_designs_service.dart';
import '../theme/theme.dart';
import '../services/ad_service.dart';

class ExportScreen extends StatefulWidget {
  final String imagePath;
  final Template template;
  final String deceasedName;
  final String lifespanDates;
  final String designTitle;

  const ExportScreen({
    super.key,
    required this.imagePath,
    required this.template,
    required this.deceasedName,
    required this.lifespanDates,
    this.designTitle = 'Untitled Memorial',
  });

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  bool _isSavingDevice = false;
  bool _isSavingApp = false;
  bool _hasSavedToProjects = false;
  late String _currentTitle;
  late TextEditingController _titleController;

  void _closeExportScreen() {
    Navigator.pop(context, {
      'title': _currentTitle,
      'savedToProjects': _hasSavedToProjects,
    });
  }

  @override
  void initState() {
    super.initState();
    _currentTitle = widget.designTitle;
    _titleController = TextEditingController(text: _currentTitle);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }


  Future<void> _saveToDevice() async {
    setState(() {
      _isSavingDevice = true;
    });

    try {
      ApiService.trackTemplateAction(widget.template.id, 'download');
      final safeName = _currentTitle.replaceAll(' ', '_').replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '');
      final downloadDir = Directory('/storage/emulated/0/Download');
      if (await downloadDir.exists()) {
        final fileName = '${safeName}_${DateTime.now().millisecondsSinceEpoch}.png';
        final destFile = File('${downloadDir.path}/$fileName');
        
        await File(widget.imagePath).copy(destFile.path);
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Tribute saved to Downloads: $fileName'),
              backgroundColor: Colors.green[800],
            ),
          );
        }
      } else {
        // Fallback to app documents
        final appDocDir = await getApplicationDocumentsDirectory();
        final fileName = '${safeName}_${DateTime.now().millisecondsSinceEpoch}.png';
        final destFile = File('${appDocDir.path}/$fileName');
        
        await File(widget.imagePath).copy(destFile.path);
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Tribute saved to App Storage: $fileName'),
              backgroundColor: Colors.green[800],
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save: $e'),
            backgroundColor: Colors.red[800],
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingDevice = false;
        });
      }
    }
  }

  Future<void> _saveToAppDashboard() async {
    setState(() {
      _isSavingApp = true;
    });

    try {
      final updatedTemplate = widget.template.copyWith(title: _currentTitle);
      final savedTemplate = await LocalDesignsService.instance.saveDesign(updatedTemplate);
      _hasSavedToProjects = true;
      widget.template.id = savedTemplate.id;
      widget.template.title = savedTemplate.title;
      widget.template.thumbnailUrl = savedTemplate.thumbnailUrl;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"$_currentTitle" saved to My Designs & Projects on this device!'),
            backgroundColor: Colors.green[800],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red[800],
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSavingApp = false;
        });
      }
    }
  }


  void _handleSaveToDevice() {
    if (_isSavingDevice) return;

    if (!AdService.instance.isRewardedAdsEnabled) {
      _saveToDevice();
      return;
    }

    // Preload Rewarded Ad just-in-time while the user reviews the confirmation dialog
    AdService.instance.preloadRewardedAd();

    bool isWaitingForAd = false;
    bool wasCancelled = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.video_library_rounded, color: AppTheme.accentNeon),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Watch Ad & Export Template',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isWaitingForAd
                    ? 'Preparing short video ad, please wait a moment...'
                    : 'Watch a short video ad to export and download your high-resolution memorial tribute to your photo library for free.',
                style: const TextStyle(fontSize: 14, height: 1.4),
              ),
              if (isWaitingForAd) ...[
                const SizedBox(height: 16),
                const Center(
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.8, color: Colors.black87),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                wasCancelled = true;
                Navigator.pop(ctx);
              },
              child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
            ),
            ElevatedButton.icon(
              onPressed: isWaitingForAd
                  ? null
                  : () async {
                      if (!AdService.instance.isRewardedAdReady) {
                        setDialogState(() {
                          isWaitingForAd = true;
                        });
                        AdService.instance.preloadRewardedAd();
                        int waitedMs = 0;
                        while (!wasCancelled &&
                            !AdService.instance.isRewardedAdReady &&
                            AdService.instance.isRewardedLoading &&
                            waitedMs < 10000) {
                          await Future.delayed(const Duration(milliseconds: 100));
                          waitedMs += 100;
                        }
                        if (wasCancelled || !mounted) return;
                      }
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (!mounted) return;
                      AdService.instance.showRewardedAd(
                        context,
                        maxWaitMs: 2000,
                        onUserEarnedReward: () {
                          _saveToDevice();
                        },
                      );
                    },
              icon: isWaitingForAd
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black54),
                    )
                  : const Icon(Icons.play_arrow_rounded, color: Colors.black),
              label: Text(
                isWaitingForAd ? 'Loading Ad...' : 'Watch Ad & Export',
                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accentNeon,
                disabledBackgroundColor: AppTheme.accentNeon.withOpacity(0.65),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) {
          _closeExportScreen();
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.backgroundCream,
        appBar: AppBar(
          title: const Text('Export Tribute', style: TextStyle(fontWeight: FontWeight.w800)),
          backgroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: _closeExportScreen,
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Tribute Name Field (compact padding)
                Card(
                  color: Colors.white,
                  elevation: 2,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                    child: Row(
                      children: [
                        const Icon(Icons.edit_note_rounded, color: AppTheme.textGray, size: 24),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _titleController,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 10),
                              border: InputBorder.none,
                              hintText: 'Enter tribute title...',
                            ),
                            onChanged: (val) {
                              setState(() {
                                _currentTitle = val.trim().isEmpty ? 'Memorial Tribute' : val.trim();
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Image Preview Card
                Center(
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 320),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 15,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.file(
                      File(widget.imagePath),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Export to Device Option Card (matched height)
                SizedBox(
                  height: 82,
                  child: Card(
                    color: Colors.white,
                    elevation: 3,
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: _isSavingDevice ? null : _handleSaveToDevice,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppTheme.accentNeon.withOpacity(0.18),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(Icons.download_rounded, color: AppTheme.textDark, size: 22),
                            ),
                            const SizedBox(width: 14),
                            const Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Export to Device',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: AppTheme.textDark),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Download high-res PNG image',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12.5, color: AppTheme.textGray),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _isSavingDevice
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppTheme.textGray),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Save to My design & Projects Option Card (exact same height)
                SizedBox(
                  height: 82,
                  child: Card(
                    color: Colors.white,
                    elevation: 3,
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: _isSavingApp ? null : _saveToAppDashboard,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppTheme.goldAccent.withOpacity(0.16),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(Icons.cloud_upload_rounded, color: AppTheme.goldAccent, size: 22),
                            ),
                            const SizedBox(width: 14),
                            const Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Save to My design & Projects',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: AppTheme.textDark),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Edit later in My Designs',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12.5, color: AppTheme.textGray),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _isSavingApp
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppTheme.textGray),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
