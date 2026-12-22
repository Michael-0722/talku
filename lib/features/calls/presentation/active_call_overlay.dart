import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/calls/presentation/call_screen.dart';

/// Describes an active call managed at the app root so it can float
/// as a draggable picture-in-picture bubble while the user uses Talku.
class ActiveCallSession {
  const ActiveCallSession({
    required this.partnerName,
    required this.isVideo,
    this.partnerId,
    this.isCaller = true,
    this.callId,
    this.onEnded,
  });

  final String partnerName;
  final bool isVideo;
  final String? partnerId;
  final bool isCaller;
  final String? callId;
  final void Function(String result)? onEnded;
}

/// Singleton controller keeping a single persistent CallScreen alive
/// across navigation, minimization, and expansion.
class ActiveCallController extends ChangeNotifier {
  ActiveCallController._();

  static final ActiveCallController instance = ActiveCallController._();

  ActiveCallSession? _session;
  bool _isMinimized = false;
  String _formattedDuration = '00:00';
  String _statusText = 'Calling...';
  bool _isMuted = false;
  bool _isVideoEnabled = false;
  bool _remoteHasVideo = false;
  RTCVideoRenderer? _remoteRenderer;
  Future<void> Function()? _onEndRequested;
  int _sessionToken = 0;

  ActiveCallSession? get session => _session;
  int get sessionToken => _sessionToken;
  bool get hasActiveCall => _session != null;
  bool get isMinimized => _isMinimized;
  String get formattedDuration => _formattedDuration;
  String get statusText => _statusText;
  bool get isMuted => _isMuted;
  bool get isVideoEnabled => _isVideoEnabled;
  bool get remoteHasVideo => _remoteHasVideo;
  RTCVideoRenderer? get remoteRenderer => _remoteRenderer;

  void startCall(ActiveCallSession session) {
    // If a call is already active with the same partner, just expand it.
    if (_session != null &&
        _session!.partnerId != null &&
        _session!.partnerId == session.partnerId) {
      maximize();
      return;
    }

    _sessionToken++;
    _session = session;
    _isMinimized = false;
    _formattedDuration = '00:00';
    _statusText = session.isCaller ? 'Calling...' : 'Connecting...';
    _isMuted = false;
    _isVideoEnabled = session.isVideo;
    _remoteHasVideo = false;
    _remoteRenderer = null;
    notifyListeners();
  }

  void bindEndHandler(Future<void> Function()? handler) {
    _onEndRequested = handler;
  }

  void minimize() {
    if (_session == null || _isMinimized) return;
    _isMinimized = true;
    notifyListeners();
  }

  void maximize() {
    if (_session == null || !_isMinimized) return;
    _isMinimized = false;
    notifyListeners();
  }

  void updateLiveInfo({
    String? formattedDuration,
    String? statusText,
    bool? isMuted,
    bool? isVideoEnabled,
    bool? remoteHasVideo,
    RTCVideoRenderer? remoteRenderer,
  }) {
    if (_session == null) return;
    if (formattedDuration != null) _formattedDuration = formattedDuration;
    if (statusText != null) _statusText = statusText;
    if (isMuted != null) _isMuted = isMuted;
    if (isVideoEnabled != null) _isVideoEnabled = isVideoEnabled;
    if (remoteHasVideo != null) _remoteHasVideo = remoteHasVideo;
    if (remoteRenderer != null) _remoteRenderer = remoteRenderer;
    notifyListeners();
  }

  Future<void> requestEnd() async {
    final handler = _onEndRequested;
    if (handler != null) {
      await handler();
    } else {
      finishCall(_formattedDuration);
    }
  }

  void finishCall(String result) {
    final callback = _session?.onEnded;
    _session = null;
    _isMinimized = false;
    _onEndRequested = null;
    _remoteRenderer = null;
    _remoteHasVideo = false;
    notifyListeners();
    callback?.call(result);
  }
}

/// App-root wrapper mounted in `MaterialApp.builder`. Keeps the active
/// `CallScreen` alive when minimized and intercepts hardware Back to float it.
class ActiveCallHost extends StatefulWidget {
  const ActiveCallHost({super.key, required this.child});

  final Widget child;

  @override
  State<ActiveCallHost> createState() => _ActiveCallHostState();
}

class _ActiveCallHostState extends State<ActiveCallHost>
    with WidgetsBindingObserver {
  final _controller = ActiveCallController.instance;
  Offset? _bubbleOffset;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_onCallChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onCallChanged);
    super.dispose();
  }

  void _onCallChanged() {
    if (mounted) setState(() {});
  }

  @override
  Future<bool> didPopRoute() async {
    // When full-screen call is visible, pressing Back floats it instead of ending.
    if (_controller.hasActiveCall && !_controller.isMinimized) {
      _controller.minimize();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final session = _controller.session;
    final isMinimized = _controller.isMinimized;

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = MediaQuery.viewPaddingOf(context);
        final isVideoCard = _controller.isVideoEnabled &&
            _controller.remoteHasVideo &&
            _controller.remoteRenderer != null;
        final cardWidth = isVideoCard ? 112.0 : 212.0;
        final cardHeight = isVideoCard ? 156.0 : 58.0;

        final minX = 8.0;
        final maxX = (constraints.maxWidth - cardWidth - 8.0)
            .clamp(minX, double.infinity);
        final minY = padding.top + 8.0;
        final maxY =
            (constraints.maxHeight - cardHeight - padding.bottom - 8.0)
                .clamp(minY, double.infinity);

        final current = _bubbleOffset ?? Offset(maxX, minY + 56.0);
        final clampedX = current.dx.clamp(minX, maxX);
        final clampedY = current.dy.clamp(minY, maxY);

        return Stack(
          children: [
            // Normal app Navigator (always usable when call is minimized).
            widget.child,

            // Single persistent CallScreen mounted above Navigator, inside its own
            // Overlay so IconButton tooltips and Material overlays work properly.
            if (session != null)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: isMinimized,
                  child: Offstage(
                    offstage: isMinimized,
                    child: _StaticOverlay(
                      child: Material(
                        color: TalkuColors.darkCanvas,
                        child: CallScreen(
                          key: ValueKey(
                            'active_call_${_controller.sessionToken}',
                          ),
                          partnerId: session.partnerId,
                          partnerName: session.partnerName,
                          isVideo: session.isVideo,
                          isCaller: session.isCaller,
                          callId: session.callId,
                          managedByOverlay: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Keep remote audio renderer active (not Offstage) while minimized
            // so Web / iOS Safari never mutes audio when switching back to chat.
            if (session != null &&
                isMinimized &&
                !isVideoCard &&
                _controller.remoteRenderer != null)
              Positioned(
                left: 0,
                top: 0,
                width: 1,
                height: 1,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 0.01,
                    child: RTCVideoView(_controller.remoteRenderer!),
                  ),
                ),
              ),

            // Draggable floating bubble / PiP card (direct child of Stack so
            // Positioned coordinates work correctly and never stick at top-left).
            if (session != null && isMinimized)
              Positioned(
                left: clampedX,
                top: clampedY,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) {
                    setState(() {
                      _bubbleOffset = Offset(
                        (clampedX + details.delta.dx).clamp(minX, maxX),
                        (clampedY + details.delta.dy).clamp(minY, maxY),
                      );
                    });
                  },
                  onTap: _controller.maximize,
                  child: Material(
                    color: Colors.transparent,
                    child: isVideoCard
                        ? _FloatingVideoCard(
                            partnerName: session.partnerName,
                            duration: _controller.formattedDuration,
                            renderer: _controller.remoteRenderer!,
                            onEnd: _controller.requestEnd,
                          )
                        : _FloatingAudioPill(
                            partnerName: session.partnerName,
                            subtitle: _controller.formattedDuration != '00:00'
                                ? _controller.formattedDuration
                                : _controller.statusText,
                            isMuted: _controller.isMuted,
                            onEnd: _controller.requestEnd,
                          ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FloatingAudioPill extends StatelessWidget {
  const _FloatingAudioPill({
    required this.partnerName,
    required this.subtitle,
    required this.isMuted,
    required this.onEnd,
  });

  final String partnerName;
  final String subtitle;
  final bool isMuted;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 212,
      height: 58,
      padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
      decoration: BoxDecoration(
        color: TalkuColors.darkSurface,
        borderRadius: BorderRadius.circular(29),
        border: Border.all(color: TalkuColors.darkBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            offset: Offset(0, 8),
            blurRadius: 20,
          ),
        ],
      ),
      child: Row(
        children: [
          TalkuAvatar(
            name: partnerName,
            radius: 19,
            isOnline: true,
            showOnlineDot: true,
            dotBorderColor: TalkuColors.darkSurface,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  partnerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: TalkuColors.darkPrimaryInk,
                  ),
                ),
                Row(
                  children: [
                    if (isMuted) ...[
                      const Icon(
                        Icons.mic_off_rounded,
                        size: 11,
                        color: TalkuColors.darkMutedInk,
                      ),
                      const SizedBox(width: 3),
                    ],
                    Flexible(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: TalkuColors.signalMint,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 36,
            height: 36,
            child: IconButton(
              onPressed: onEnd,
              style: IconButton.styleFrom(
                backgroundColor: TalkuColors.coralRed,
                foregroundColor: Colors.white,
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(Icons.call_end_rounded, size: 17),
            ),
          ),
        ],
      ),
    );
  }
}

class _StaticOverlay extends StatefulWidget {
  const _StaticOverlay({required this.child});

  final Widget child;

  @override
  State<_StaticOverlay> createState() => _StaticOverlayState();
}

class _StaticOverlayState extends State<_StaticOverlay> {
  late final OverlayEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = OverlayEntry(
      builder: (_) => widget.child,
    );
  }

  @override
  void didUpdateWidget(covariant _StaticOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != widget.child) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _entry.markNeedsBuild();
      });
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(initialEntries: [_entry]);
  }
}

class _FloatingVideoCard extends StatelessWidget {
  const _FloatingVideoCard({
    required this.partnerName,
    required this.duration,
    required this.renderer,
    required this.onEnd,
  });

  final String partnerName;
  final String duration;
  final RTCVideoRenderer renderer;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 112,
      height: 156,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: TalkuColors.darkSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: TalkuColors.darkBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            offset: Offset(0, 8),
            blurRadius: 22,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: RTCVideoView(
              renderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
          ),
          Positioned(
            right: 6,
            top: 6,
            child: GestureDetector(
              onTap: onEnd,
              child: Container(
                width: 26,
                height: 26,
                decoration: const BoxDecoration(
                  color: TalkuColors.coralRed,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.call_end_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          Positioned(
            left: 6,
            right: 6,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.58),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                duration,
                textAlign: TextAlign.center,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
