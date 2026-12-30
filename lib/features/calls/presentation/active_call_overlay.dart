import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/calls/presentation/call_screen.dart';
import 'package:talku/services/system_pip_service.dart';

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
  bool _isFrontCamera = true;
  bool _remoteHasVideo = false;
  RTCVideoRenderer? _localRenderer;
  RTCVideoRenderer? _remoteRenderer;
  Future<void> Function()? _onEndRequested;
  VoidCallback? _onToggleMuteRequested;
  int _sessionToken = 0;

  ActiveCallSession? get session => _session;
  int get sessionToken => _sessionToken;
  bool get hasActiveCall => _session != null;
  bool get isMinimized => _isMinimized;
  String get formattedDuration => _formattedDuration;
  String get statusText => _statusText;
  bool get isMuted => _isMuted;
  bool get isVideoEnabled => _isVideoEnabled;
  bool get isFrontCamera => _isFrontCamera;
  bool get remoteHasVideo => _remoteHasVideo;
  RTCVideoRenderer? get localRenderer => _localRenderer;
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
    _isFrontCamera = true;
    _remoteHasVideo = false;
    _localRenderer = null;
    _remoteRenderer = null;
    notifyListeners();
  }

  void bindEndHandler(Future<void> Function()? handler) {
    _onEndRequested = handler;
  }

  void bindToggleMuteHandler(VoidCallback? handler) {
    _onToggleMuteRequested = handler;
  }

  void requestToggleMute() {
    _onToggleMuteRequested?.call();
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
    bool? isFrontCamera,
    bool? remoteHasVideo,
    RTCVideoRenderer? localRenderer,
    RTCVideoRenderer? remoteRenderer,
  }) {
    if (_session == null) return;
    if (formattedDuration != null) _formattedDuration = formattedDuration;
    if (statusText != null) _statusText = statusText;
    if (isMuted != null) _isMuted = isMuted;
    if (isVideoEnabled != null) _isVideoEnabled = isVideoEnabled;
    if (isFrontCamera != null) _isFrontCamera = isFrontCamera;
    if (remoteHasVideo != null) _remoteHasVideo = remoteHasVideo;
    if (localRenderer != null) _localRenderer = localRenderer;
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
    _onToggleMuteRequested = null;
    _localRenderer = null;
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
  bool _isDragging = false;
  int _lastSessionToken = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemPipService.ensureInitialized();
    SystemPipService.isInSystemPip.addListener(_onPipChanged);
    _controller.addListener(_onCallChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemPipService.isInSystemPip.removeListener(_onPipChanged);
    _controller.removeListener(_onCallChanged);
    unawaited(SystemPipService.setCallActive(active: false, isVideo: false));
    super.dispose();
  }

  void _onPipChanged() {
    if (mounted) setState(() {});
  }

  void _onCallChanged() {
    if (_controller.sessionToken != _lastSessionToken) {
      _lastSessionToken = _controller.sessionToken;
      _bubbleOffset = null;
      _isDragging = false;
    }
    unawaited(
      SystemPipService.setCallActive(
        active: _controller.hasActiveCall,
        isVideo: (_controller.session?.isVideo ?? false) ||
            _controller.isVideoEnabled,
      ),
    );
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
    final inSystemPip = SystemPipService.isInSystemPip.value;
    // While Android is in System PiP over the Home screen, show CallScreen full-bleed
    // inside the tiny OS PiP window rather than an in-app card over chat.
    final isMinimized = _controller.isMinimized && !inSystemPip;

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = MediaQuery.viewPaddingOf(context);
        final isDesktop = constraints.maxWidth >= 768;
        final isVideoCard = session != null &&
            (session.isVideo ||
                _controller.isVideoEnabled ||
                _controller.remoteHasVideo);
        final cardWidth = isVideoCard ? (isDesktop ? 280.0 : 132.0) : 212.0;
        final cardHeight = isVideoCard ? (isDesktop ? 172.0 : 188.0) : 58.0;

        final edgeMargin = isDesktop ? 18.0 : 10.0;
        final minX = edgeMargin;
        final maxX = (constraints.maxWidth - cardWidth - edgeMargin)
            .clamp(minX, double.infinity);
        final minY = padding.top + (isDesktop ? 18.0 : 58.0);
        final bottomReserve = padding.bottom + (isDesktop ? 76.0 : 68.0);
        final maxY = (constraints.maxHeight - cardHeight - bottomReserve)
            .clamp(minY, double.infinity);

        // Messenger-style default anchor:
        // - Mobile: top-right just below the chat header (leaves keyboard & chat clear)
        // - Desktop web: bottom-right floating mini-window above the composer
        final defaultOffset = isDesktop
            ? Offset(maxX, maxY)
            : Offset(maxX, minY);
        final current = _bubbleOffset ?? defaultOffset;
        final clampedX = current.dx.clamp(minX, maxX);
        final clampedY = current.dy.clamp(minY, maxY);
        final showingRemoteVideoInCard = isVideoCard &&
            _controller.remoteHasVideo &&
            _controller.remoteRenderer != null;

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
                    child: Overlay.wrap(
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
            // whenever the floating card isn't already displaying remoteRenderer
            // so Web / iOS Safari never silences call audio.
            if (session != null &&
                isMinimized &&
                !showingRemoteVideoInCard &&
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

            // Messenger-style draggable floating video window / audio pill with
            // smooth magnetic edge-snapping on release.
            if (session != null && isMinimized)
              AnimatedPositioned(
                duration: _isDragging
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: clampedX,
                top: clampedY,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => setState(() => _isDragging = true),
                  onPanUpdate: (details) {
                    setState(() {
                      _bubbleOffset = Offset(
                        (clampedX + details.delta.dx).clamp(minX, maxX),
                        (clampedY + details.delta.dy).clamp(minY, maxY),
                      );
                    });
                  },
                  onPanEnd: (_) {
                    final midX = (minX + maxX) / 2;
                    final snapX = clampedX < midX ? minX : maxX;
                    setState(() {
                      _isDragging = false;
                      _bubbleOffset = Offset(snapX, clampedY);
                    });
                  },
                  onPanCancel: () => setState(() => _isDragging = false),
                  onTap: _controller.maximize,
                  child: Material(
                    color: Colors.transparent,
                    child: isVideoCard
                        ? _FloatingVideoCard(
                            width: cardWidth,
                            height: cardHeight,
                            isDesktop: isDesktop,
                            partnerName: session.partnerName,
                            subtitle: _controller.formattedDuration != '00:00'
                                ? _controller.formattedDuration
                                : _controller.statusText,
                            isMuted: _controller.isMuted,
                            isVideoEnabled: _controller.isVideoEnabled,
                            isFrontCamera: _controller.isFrontCamera,
                            remoteHasVideo: _controller.remoteHasVideo,
                            remoteRenderer: _controller.remoteRenderer,
                            localRenderer: _controller.localRenderer,
                            onExpand: _controller.maximize,
                            onPopOut: SystemPipService.canPopOut
                                ? () => unawaited(
                                      SystemPipService.enterPopOutPip(),
                                    )
                                : null,
                            onToggleMute: _controller.requestToggleMute,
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

class _FloatingVideoCard extends StatelessWidget {
  const _FloatingVideoCard({
    required this.width,
    required this.height,
    required this.isDesktop,
    required this.partnerName,
    required this.subtitle,
    required this.isMuted,
    required this.isVideoEnabled,
    required this.isFrontCamera,
    required this.remoteHasVideo,
    required this.remoteRenderer,
    required this.localRenderer,
    required this.onExpand,
    required this.onToggleMute,
    required this.onEnd,
    this.onPopOut,
  });

  final double width;
  final double height;
  final bool isDesktop;
  final String partnerName;
  final String subtitle;
  final bool isMuted;
  final bool isVideoEnabled;
  final bool isFrontCamera;
  final bool remoteHasVideo;
  final RTCVideoRenderer? remoteRenderer;
  final RTCVideoRenderer? localRenderer;
  final VoidCallback onExpand;
  final VoidCallback? onPopOut;
  final VoidCallback onToggleMute;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final showRemote = remoteHasVideo && remoteRenderer != null;
    final showLocalMini = isVideoEnabled && localRenderer != null;
    final miniW = isDesktop ? 76.0 : 42.0;
    final miniH = isDesktop ? 52.0 : 58.0;

    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: TalkuColors.darkSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x88000000),
            offset: Offset(0, 10),
            blurRadius: 26,
          ),
        ],
      ),
      child: Stack(
        children: [
          // Main remote video (or partner avatar fallback while connecting)
          Positioned.fill(
            child: showRemote
                ? RTCVideoView(
                    remoteRenderer!,
                    objectFit:
                        RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  )
                : Container(
                    color: TalkuColors.darkCanvas,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TalkuAvatar(
                            name: partnerName,
                            radius: isDesktop ? 28 : 24,
                            isOnline: true,
                            showOnlineDot: true,
                            dotBorderColor: TalkuColors.darkCanvas,
                          ),
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              partnerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: TalkuColors.darkPrimaryInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),

          // Messenger-style mini self-camera PiP tucked inside top-right corner
          if (showLocalMini)
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                width: miniW,
                height: miniH,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: TalkuColors.darkSubtleSurface,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 1,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: RTCVideoView(
                  localRenderer!,
                  mirror: isFrontCamera,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
            ),

          // Top-left live timer pill (on desktop also shows partner name)
          Positioned(
            left: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.56),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: TalkuColors.signalMint,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isDesktop ? '$partnerName · $subtitle' : subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom gradient scrim + quick controls (Mute, Expand, End)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                8,
                16,
                8,
                isDesktop ? 8 : 7,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.72),
                  ],
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _MiniCallAction(
                    icon: isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    tooltip: isMuted ? 'Unmute' : 'Mute',
                    background: isMuted
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.2),
                    foreground: isMuted
                        ? TalkuColors.pineCharcoal
                        : Colors.white,
                    onTap: onToggleMute,
                  ),
                  if (onPopOut != null)
                    _MiniCallAction(
                      icon: Icons.picture_in_picture_rounded,
                      tooltip: 'Pop out video window',
                      background: Colors.white.withValues(alpha: 0.2),
                      foreground: Colors.white,
                      onTap: onPopOut!,
                    ),
                  _MiniCallAction(
                    icon: Icons.open_in_full_rounded,
                    tooltip: 'Expand call',
                    background: Colors.white.withValues(alpha: 0.2),
                    foreground: Colors.white,
                    onTap: onExpand,
                  ),
                  _MiniCallAction(
                    icon: Icons.call_end_rounded,
                    tooltip: 'End call',
                    background: TalkuColors.coralRed,
                    foreground: Colors.white,
                    onTap: onEnd,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniCallAction extends StatelessWidget {
  const _MiniCallAction({
    required this.icon,
    required this.tooltip,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tooltip,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: background,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 15, color: foreground),
        ),
      ),
    );
  }
}
