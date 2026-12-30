import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/utils/net_guard.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/calls/data/call_repository.dart';
import 'package:talku/features/calls/data/call_ring_service.dart';
import 'package:talku/features/calls/data/signaling_service.dart';
import 'package:talku/features/calls/data/webrtc_service.dart';
import 'package:talku/features/calls/presentation/active_call_overlay.dart';
import 'package:talku/services/push_callkit_service.dart';
import 'package:talku/services/supabase_service.dart';
import 'package:talku/services/system_pip_service.dart';

/// Restrained, native iOS/Signal-style Audio & Video Call screen:
/// zero radial glow blobs, zero SaaS lock badges, clean centered header & timer.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.partnerName,
    required this.isVideo,
    this.partnerId,
    this.isCaller = true,
    this.callId,
    this.managedByOverlay = false,
  });

  final String partnerName;
  final bool isVideo;
  final String? partnerId;
  final bool isCaller;
  final String? callId;
  final bool managedByOverlay;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

enum _CallPhase { initializing, ringing, connecting, active, reconnecting, ended }

class _CallScreenState extends State<CallScreen> {
  final _callRepo = CallRepository();
  final _ringService = CallRingService();
  final _signaling = SignalingService();
  final _webrtc = WebRtcService();

  late bool _isVideoEnabled = widget.isVideo;
  late bool _isSpeaker = widget.isVideo;
  bool _isMuted = false;
  bool _isFrontCamera = true;
  bool _remoteHasVideo = false;
  String? _activeCallId;
  RealtimeChannel? _callStatusChannel;
  String _statusText = 'Connected · HD Audio';
  int _elapsedSeconds = 0;
  Timer? _timer;
  Timer? _ringTimeoutTimer;
  Timer? _acceptRetryTimer;
  _CallPhase _phase = _CallPhase.initializing;
  bool _offerSent = false;
  bool _offerReceived = false;
  bool _isEnding = false;
  int _iceRestartCount = 0;
  DateTime _lastIceRestartAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _isSplitLayout = false;
  Offset? _pipOffset;

  bool get _isLive => SupabaseService.isReady && widget.partnerId != null;
  bool get _isConnected => _phase == _CallPhase.active;
  bool get _isClosing => _phase == _CallPhase.ended;

  @override
  void initState() {
    super.initState();
    _activeCallId = widget.callId;
    if (widget.managedByOverlay) {
      ActiveCallController.instance.bindEndHandler(_endCall);
      ActiveCallController.instance.bindToggleMuteHandler(_toggleMute);
    }
    if (_isLive) {
      _statusText = widget.isCaller ? 'Calling...' : 'Connecting...';
      _startLiveCall();
    } else {
      _startTimer();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncOverlayState();
    });
  }

  void _toggleMute() {
    if (!mounted) return;
    setState(() => _isMuted = !_isMuted);
    if (_isLive) _webrtc.setMuted(_isMuted);
    _syncOverlayState();
  }

  void _syncOverlayState() {
    if (!widget.managedByOverlay) return;
    ActiveCallController.instance.updateLiveInfo(
      formattedDuration: _formattedDuration,
      statusText: _statusText,
      isMuted: _isMuted,
      isVideoEnabled: _isVideoEnabled,
      isFrontCamera: _isFrontCamera,
      remoteHasVideo: _remoteHasVideo,
      localRenderer: _isLive ? _webrtc.localRenderer : null,
      remoteRenderer: _isLive ? _webrtc.remoteRenderer : null,
    );
  }

  void _setStatus(String text) {
    if (!mounted) return;
    setState(() => _statusText = text);
    _syncOverlayState();
  }

  void _closeWithResult(String result) {
    if (_isClosing) return;
    _phase = _CallPhase.ended;
    unawaited(_ringService.stop());
    _timer?.cancel();
    _ringTimeoutTimer?.cancel();
    _acceptRetryTimer?.cancel();
    if (widget.managedByOverlay) {
      ActiveCallController.instance.finishCall(result);
    } else if (mounted) {
      Navigator.of(context).pop(result);
    }
  }

  void _attemptIceRestart(String statusLabel) {
    if (_isClosing) return;
    final now = DateTime.now();
    if (_iceRestartCount >= 3) {
      _setStatus('Connection lost');
      return;
    }
    if (now.difference(_lastIceRestartAt).inSeconds < 3) return;
    _lastIceRestartAt = now;
    _iceRestartCount++;
    _phase = _CallPhase.reconnecting;
    _setStatus(statusLabel);
    NetGuard.logOp(
      'call.iceRestart',
      id: _activeCallId,
      state: 'attempt_$_iceRestartCount',
    );
    unawaited(_webrtc.restartIce());
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _elapsedSeconds++);
        _syncOverlayState();
      }
    });
  }

  Future<void> _startLiveCall() async {
    final partnerId = widget.partnerId!;

    _webrtc.onIceCandidate = (candidate) {
      _signaling.send('ice-candidate', {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };

    _webrtc.onRemoteStream = () {
      if (!mounted) return;
      setState(() => _remoteHasVideo = true);
      _syncOverlayState();
    };

    _webrtc.onConnectionState = (state) {
      if (!mounted || _isClosing) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _markConnected();
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _attemptIceRestart('Reconnecting...');
      }
    };

    _webrtc.onIceConnectionState = (state) {
      if (!mounted || _isClosing) return;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _markConnected();
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateChecking) {
        _setStatus('Connecting media...');
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        _attemptIceRestart('Connection failed — retrying...');
      } else if (state ==
          RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        _attemptIceRestart('Reconnecting...');
      }
    };

    try {
      await _webrtc.initialize(isVideo: widget.isVideo);
      await _signaling.join(
        partnerId: partnerId,
        onSignal: _handleSignal,
      );

      if (widget.isCaller) {
        _phase = _CallPhase.ringing;
        _activeCallId ??= await _callRepo.createCall(
          calleeId: partnerId,
          isVideo: widget.isVideo,
        );
        unawaited(_ringService.startRingback());
        if (_activeCallId != null) {
          _callStatusChannel = _callRepo.subscribeCallStatus(
            callId: _activeCallId!,
            subscriberTag: 'caller',
            onStatusChanged: (status) {
              if (!mounted) return;
              if (status == 'active' && !_offerSent) {
                _sendOffer();
              } else if (status == 'declined' ||
                  status == 'ended' ||
                  status == 'missed') {
                unawaited(_ringService.stop());
                _closeWithResult(_formattedDuration);
              }
            },
          );
          final myUser = SupabaseService.client.auth.currentUser;
          final myName = (myUser?.userMetadata?['display_name'] as String?) ??
              'Talku User';
          await PushCallkitService.notifyIncomingCall(
            callId: _activeCallId!,
            calleeId: partnerId,
            callerName: myName,
            isVideo: widget.isVideo,
          );
          _ringTimeoutTimer?.cancel();
          _ringTimeoutTimer = Timer(const Duration(seconds: 45), () async {
            if (!mounted || _isClosing || _offerSent || _isConnected) return;
            await _ringService.stop();
            await _signaling.send('hangup', {'call_id': _activeCallId});
            if (_activeCallId != null) {
              await _callRepo.updateCallStatus(
                callId: _activeCallId!,
                status: 'missed',
              );
            }
            if (mounted) _closeWithResult('Missed');
          });
        }
      } else {
        _phase = _CallPhase.connecting;
        _setStatus('Connecting...');
        if (_activeCallId != null) {
          _callStatusChannel = _callRepo.subscribeCallStatus(
            callId: _activeCallId!,
            subscriberTag: 'callee',
            onStatusChanged: (status) {
              if (!mounted || _isClosing) return;
              if (status == 'declined' ||
                  status == 'ended' ||
                  status == 'missed') {
                _closeWithResult(_formattedDuration);
              }
            },
          );
          await _callRepo.updateCallStatus(
            callId: _activeCallId!,
            status: 'active',
          );
        }
        await _signaling.send('call-accepted', {'call_id': _activeCallId});
        _acceptRetryTimer?.cancel();
        _acceptRetryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
          if (!mounted || _isClosing || _offerReceived) {
            _acceptRetryTimer?.cancel();
            return;
          }
          _signaling.send('call-accepted', {'call_id': _activeCallId});
        });
      }
    } catch (e, st) {
      debugPrint('Talku Call error: $e\n$st');
      unawaited(_ringService.stop());
      if (mounted) {
        setState(() => _statusText = 'Unable to start call: $e');
      }
    }
  }

  void _markConnected() {
    if (_isClosing) return;
    _phase = _CallPhase.active;
    _iceRestartCount = 0;
    _ringTimeoutTimer?.cancel();
    _acceptRetryTimer?.cancel();
    unawaited(_releaseRingAndRestoreAudio());
    _setStatus(widget.isVideo ? 'Connected · Video' : 'Connected · HD Audio');
    if (_timer == null || !_timer!.isActive) {
      _startTimer();
    }
    if (_activeCallId != null) {
      _callRepo.updateCallStatus(callId: _activeCallId!, status: 'active');
    }
  }

  Future<void> _releaseRingAndRestoreAudio() async {
    await _ringService.stop();
    if (_isLive && !_isClosing) {
      await _webrtc.ensureAudioActive(
        muted: _isMuted,
        speakerOn: _isSpeaker,
      );
    }
  }

  Future<void> _sendOffer() async {
    if (_offerSent || _isClosing) return;
    _offerSent = true;
    _ringTimeoutTimer?.cancel();
    await _releaseRingAndRestoreAudio();
    _setStatus('Connecting...');
    final offer = await _webrtc.createOffer();
    await _signaling.send('offer', {'sdp': offer.sdp, 'sdpType': offer.type});
  }

  Future<void> _handleSignal(String event, Map<String, dynamic> payload) async {
    debugPrint('Talku Signal received: $event');
    try {
      switch (event) {
        case 'call-accepted':
          await _sendOffer();
        case 'offer':
          if (_offerReceived) return;
          _offerReceived = true;
          _acceptRetryTimer?.cancel();
          if (mounted) setState(() => _statusText = 'Sending answer...');
          final desc = RTCSessionDescription(
            payload['sdp'] as String?,
            (payload['sdpType'] as String?) ?? 'offer',
          );
          await _webrtc.setRemoteDescription(desc);
          final answer = await _webrtc.createAnswer();
          await _signaling.send('answer', {
            'sdp': answer.sdp,
            'sdpType': answer.type,
          });
        case 'answer':
          if (mounted) setState(() => _statusText = 'Connecting media...');
          final desc = RTCSessionDescription(
            payload['sdp'] as String?,
            (payload['sdpType'] as String?) ?? 'answer',
          );
          await _webrtc.setRemoteDescription(desc);
        case 'ice-candidate':
          final candidate = RTCIceCandidate(
            payload['candidate'] as String?,
            payload['sdpMid'] as String?,
            (payload['sdpMLineIndex'] as num?)?.toInt(),
          );
          await _webrtc.addIceCandidate(candidate);
        case 'hangup':
        case 'decline':
          unawaited(_ringService.stop());
          if (mounted) _closeWithResult(_formattedDuration);
      }
    } catch (e, st) {
      debugPrint('Talku Signal ERROR ($event): $e\n$st');
      if (mounted) setState(() => _statusText = 'Signal error: $e');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ringTimeoutTimer?.cancel();
    _acceptRetryTimer?.cancel();
    if (widget.managedByOverlay) {
      ActiveCallController.instance.bindEndHandler(null);
      ActiveCallController.instance.bindToggleMuteHandler(null);
    }
    unawaited(_ringService.dispose());
    unawaited(SupabaseService.removeChannel(_callStatusChannel));
    _callStatusChannel = null;
    unawaited(_signaling.leave());
    unawaited(_webrtc.dispose());
    super.dispose();
  }

  String get _formattedDuration {
    final mins = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _endCall() async {
    if (_isClosing || _isEnding) return;
    _isEnding = true;
    final wasAnswered = _isConnected || _offerSent || !widget.isCaller;
    final finalStatus = wasAnswered ? 'ended' : 'missed';
    final resultLabel = wasAnswered ? _formattedDuration : 'Missed';
    unawaited(_ringService.stop());
    if (_isLive) {
      try {
        await Future.wait<void>([
          _signaling
              .send('hangup', {'call_id': _activeCallId})
              .timeout(NetGuard.hangupTimeout),
          if (_activeCallId != null)
            _callRepo.updateCallStatus(
              callId: _activeCallId!,
              status: finalStatus,
            ),
          PushCallkitService.endAllCalls(),
        ]).timeout(NetGuard.hangupTimeout);
      } catch (e) {
        NetGuard.logOp('call.end', id: _activeCallId, state: 'timeout', error: e);
      }
    }
    if (mounted) _closeWithResult(resultLabel);
  }

  Future<void> _handlePopOutPip() async {
    final popped = await SystemPipService.enterPopOutPip();
    if (!popped && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pop-out window activates once video is connected.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = Scaffold(
      backgroundColor: TalkuColors.darkCanvas,
      body: ValueListenableBuilder<bool>(
        valueListenable: SystemPipService.isInSystemPip,
        builder: (context, inSystemPip, _) {
          final showRemoteVideo =
              _isVideoEnabled && _isLive && _remoteHasVideo;

          // Clean full-bleed OS PiP window when Android shrinks Talku over Home/other apps.
          if (inSystemPip) {
            return Stack(
              children: [
                Positioned.fill(
                  child: showRemoteVideo
                      ? RTCVideoView(
                          _webrtc.remoteRenderer,
                          objectFit:
                              RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        )
                      : _buildAvatarPlaceholder(
                          name: widget.partnerName,
                          subtitle: _formattedDuration,
                          avatarRadius: 28,
                        ),
                ),
                if (_isVideoEnabled && _isLive)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Container(
                      width: 42,
                      height: 58,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.4),
                        ),
                      ),
                      child: RTCVideoView(
                        _webrtc.localRenderer,
                        mirror: _isFrontCamera,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      ),
                    ),
                  ),
              ],
            );
          }

          return SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;
                final isDesktop = width >= 768;
                final isWideBar = width >= 600;
                final useSplitView =
                    isDesktop && _isVideoEnabled && _isSplitLayout;

            // Dynamic PiP sizing: 16:9 landscape on desktop (Messenger Web),
            // compact portrait on phones.
            final pipW = isDesktop ? 224.0 : 104.0;
            final pipH = isDesktop ? 132.0 : 148.0;
            final minPipX = isDesktop ? 24.0 : 12.0;
            final maxPipX = (width - pipW - minPipX)
                .clamp(minPipX, double.infinity);
            final minPipY = isDesktop ? 72.0 : 64.0;
            final bottomDockReserve = isDesktop ? 124.0 : 140.0;
            final maxPipY = (height - pipH - bottomDockReserve)
                .clamp(minPipY, double.infinity);

            // Default PiP position: bottom-right on desktop (Messenger Web),
            // top-right on mobile.
            final defaultPip = isDesktop
                ? Offset(maxPipX, maxPipY)
                : Offset(maxPipX, minPipY + 8);
            final currentPip = _pipOffset ?? defaultPip;
            final pipLeft = currentPip.dx.clamp(minPipX, maxPipX);
            final pipTop = currentPip.dy.clamp(minPipY, maxPipY);

            return Stack(
              children: [
                // Keep remote RTCVideoView mounted for audio playback on Web / iOS Safari
                // even in audio-only calls (browsers silence unmounted remote audio tracks).
                if (_isLive && !showRemoteVideo)
                  Positioned(
                    left: 0,
                    top: 0,
                    width: 1,
                    height: 1,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.01,
                        child: RTCVideoView(_webrtc.remoteRenderer),
                      ),
                    ),
                  ),

                // Main Call Stage: Messenger-style responsive Desktop Split / Stage
                // vs full-bleed Mobile layout.
                if (useSplitView)
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 72, 24, 118),
                      child: Row(
                        children: [
                          Expanded(
                            child: _VideoStageTile(
                              label: widget.partnerName,
                              isOnline: _isConnected,
                              child: showRemoteVideo
                                  ? RTCVideoView(
                                      _webrtc.remoteRenderer,
                                      objectFit: RTCVideoViewObjectFit
                                          .RTCVideoViewObjectFitContain,
                                    )
                                  : _buildAvatarPlaceholder(
                                      name: widget.partnerName,
                                      subtitle: _elapsedSeconds > 0
                                          ? '$_statusText · $_formattedDuration'
                                          : _statusText,
                                      avatarRadius: 54,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _VideoStageTile(
                              label: 'You',
                              isOnline: true,
                              trailing: _buildSwitchCameraButton(),
                              child: _isLive
                                  ? RTCVideoView(
                                      _webrtc.localRenderer,
                                      mirror: _isFrontCamera,
                                      objectFit: RTCVideoViewObjectFit
                                          .RTCVideoViewObjectFitCover,
                                    )
                                  : _buildAvatarPlaceholder(
                                      name: 'You',
                                      subtitle: _isFrontCamera
                                          ? 'Camera preview (Front)'
                                          : 'Camera preview (Back)',
                                      avatarRadius: 48,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (showRemoteVideo)
                  Positioned.fill(
                    child: isDesktop
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(24, 72, 24, 118),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  color: Color(0xFF080A0C),
                                ),
                                child: RTCVideoView(
                                  _webrtc.remoteRenderer,
                                  objectFit: RTCVideoViewObjectFit
                                      .RTCVideoViewObjectFitContain,
                                ),
                              ),
                            ),
                          )
                        : RTCVideoView(
                            _webrtc.remoteRenderer,
                            objectFit: RTCVideoViewObjectFit
                                .RTCVideoViewObjectFitCover,
                          ),
                  )
                else
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: isDesktop ? 64 : 44,
                        bottom: isDesktop ? 118 : 136,
                      ),
                      child: _buildAvatarPlaceholder(
                        name: widget.partnerName,
                        subtitle: _elapsedSeconds > 0
                            ? '$_statusText · $_formattedDuration'
                            : _statusText,
                        avatarRadius: isDesktop ? 68 : 56,
                      ),
                    ),
                  ),

                // Top Header Bar: Minimize (left), Partner & Timer pill (center),
                // and Desktop Split/PiP Layout Toggle (right during video calls).
                Positioned(
                  left: isDesktop ? 24 : 14,
                  right: isDesktop ? 24 : 14,
                  top: 12,
                  child: Row(
                    children: [
                      if (widget.managedByOverlay)
                        Tooltip(
                          message: 'Minimize call',
                          child: SizedBox(
                            width: 42,
                            height: 42,
                            child: IconButton(
                              onPressed: ActiveCallController.instance.minimize,
                              style: IconButton.styleFrom(
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.12),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 26,
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox(width: 42),
                      Expanded(
                        child: Center(
                          child: (showRemoteVideo || useSplitView)
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.48),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.08),
                                    ),
                                  ),
                                  child: Text(
                                    _elapsedSeconds > 0
                                        ? '${widget.partnerName} · $_formattedDuration'
                                        : '${widget.partnerName} · $_statusText',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (SystemPipService.canPopOut && _isVideoEnabled)
                            Tooltip(
                              message: 'Pop out video window',
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: IconButton(
                                  onPressed: _handlePopOutPip,
                                  style: IconButton.styleFrom(
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.12),
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(
                                    Icons.picture_in_picture_rounded,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          if (SystemPipService.canPopOut &&
                              _isVideoEnabled &&
                              isDesktop)
                            const SizedBox(width: 8),
                          if (isDesktop && _isVideoEnabled)
                            Tooltip(
                              message: _isSplitLayout
                                  ? 'Switch to Picture-in-Picture'
                                  : 'Switch to Side-by-Side view',
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: IconButton(
                                  onPressed: () {
                                    setState(
                                      () => _isSplitLayout = !_isSplitLayout,
                                    );
                                  },
                                  style: IconButton.styleFrom(
                                    backgroundColor: _isSplitLayout
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.12),
                                    foregroundColor: _isSplitLayout
                                        ? TalkuColors.pineCharcoal
                                        : Colors.white,
                                  ),
                                  icon: Icon(
                                    _isSplitLayout
                                        ? Icons.picture_in_picture_alt_rounded
                                        : Icons.view_column_rounded,
                                    size: 20,
                                  ),
                                ),
                              ),
                            )
                          else if (!(SystemPipService.canPopOut &&
                              _isVideoEnabled))
                            const SizedBox(width: 42),
                        ],
                      ),
                    ],
                  ),
                ),

                // Draggable Local PiP preview (hidden when Desktop Side-by-Side is active)
                if (_isVideoEnabled && !useSplitView)
                  Positioned(
                    left: pipLeft,
                    top: pipTop,
                    child: GestureDetector(
                      onPanUpdate: (details) {
                        setState(() {
                          _pipOffset = Offset(
                            (pipLeft + details.delta.dx)
                                .clamp(minPipX, maxPipX),
                            (pipTop + details.delta.dy)
                                .clamp(minPipY, maxPipY),
                          );
                        });
                      },
                      child: Container(
                        width: pipW,
                        height: pipH,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: TalkuColors.darkSubtleSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              offset: Offset(0, 8),
                              blurRadius: 20,
                            ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            if (_isLive)
                              Positioned.fill(
                                child: RTCVideoView(
                                  _webrtc.localRenderer,
                                  mirror: _isFrontCamera,
                                  objectFit: RTCVideoViewObjectFit
                                      .RTCVideoViewObjectFitCover,
                                ),
                              )
                            else
                              Center(
                                child: Text(
                                  _isFrontCamera ? 'Front' : 'Back',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: TalkuColors.darkMutedInk,
                                  ),
                                ),
                              ),
                            if (isDesktop)
                              Positioned(
                                left: 8,
                                bottom: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.52),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'You',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              right: 6,
                              bottom: 6,
                              child: _buildSwitchCameraButton(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Responsive Call Control Bar:
                // Centered floating Messenger-style dock on desktop/tablet,
                // native spaced row on mobile phones.
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: isDesktop ? 24 : 32,
                  child: Center(
                    child: isWideBar
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: TalkuColors.darkSurface
                                  .withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(36),
                              border: Border.all(
                                color: TalkuColors.darkBorder,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x66000000),
                                  offset: Offset(0, 10),
                                  blurRadius: 24,
                                ),
                              ],
                            ),
                            child: _buildControlRow(compact: true),
                          )
                        : _buildControlRow(compact: false),
                  ),
                ),
              ],
            );
          },
        ),
      );
        },
      ),
    );

    if (widget.managedByOverlay) return scaffold;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_formattedDuration);
        }
      },
      child: scaffold,
    );
  }

  Widget _buildSwitchCameraButton() {
    return GestureDetector(
      onTap: () {
        setState(() => _isFrontCamera = !_isFrontCamera);
        if (_isLive) _webrtc.switchCamera();
        _syncOverlayState();
      },
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.cameraswitch_outlined,
          size: 16,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildAvatarPlaceholder({
    required String name,
    required String subtitle,
    required double avatarRadius,
  }) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TalkuAvatar(name: name, radius: avatarRadius),
        const SizedBox(height: 18),
        Text(
          name,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
            color: TalkuColors.darkPrimaryInk,
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              color: TalkuColors.darkMutedInk,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildControlRow({required bool compact}) {
    final buttons = <Widget>[
      _CallControlButton(
        icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
        label: _isMuted ? 'Unmute' : 'Mute',
        isActive: _isMuted,
        compact: compact,
        onTap: _toggleMute,
      ),
      _CallControlButton(
        icon: _isSpeaker ? Icons.volume_up_rounded : Icons.hearing_rounded,
        label: 'Speaker',
        isActive: _isSpeaker,
        compact: compact,
        onTap: () {
          setState(() => _isSpeaker = !_isSpeaker);
          if (_isLive) _webrtc.setSpeaker(_isSpeaker);
        },
      ),
      _CallControlButton(
        icon: _isVideoEnabled
            ? Icons.videocam_rounded
            : Icons.videocam_off_rounded,
        label: 'Video',
        isActive: _isVideoEnabled,
        compact: compact,
        onTap: () {
          if (_isLive && !_webrtc.hasVideoTrack) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Start a video call to use the camera.'),
              ),
            );
            return;
          }
          setState(() => _isVideoEnabled = !_isVideoEnabled);
          if (_isLive) _webrtc.setVideoEnabled(_isVideoEnabled);
          _syncOverlayState();
        },
      ),
      _CallControlButton(
        icon: Icons.call_end_rounded,
        label: 'End',
        isDestructive: true,
        compact: compact,
        onTap: _endCall,
      ),
    ];

    if (compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            buttons[i],
            if (i < buttons.length - 1) const SizedBox(width: 20),
          ],
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: buttons,
    );
  }
}

class _VideoStageTile extends StatelessWidget {
  const _VideoStageTile({
    required this.label,
    required this.isOnline,
    required this.child,
    this.trailing,
  });

  final String label;
  final bool isOnline;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: TalkuColors.darkSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: TalkuColors.darkBorder),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: child),
          Positioned(
            left: 14,
            bottom: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isOnline) ...[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: TalkuColors.signalMint,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (trailing != null)
            Positioned(
              right: 12,
              bottom: 12,
              child: trailing!,
            ),
        ],
      ),
    );
  }
}

class _CallControlButton extends StatelessWidget {
  const _CallControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isActive = false,
    this.isDestructive = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isActive;
  final bool isDestructive;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final bg = isDestructive
        ? TalkuColors.coralRed
        : (isActive ? Colors.white : Colors.white.withValues(alpha: 0.14));
    final fg = isDestructive
        ? Colors.white
        : (isActive ? TalkuColors.pineCharcoal : Colors.white);
    final size = compact ? 48.0 : 58.0;

    return Tooltip(
      message: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: IconButton(
              onPressed: onTap,
              style: IconButton.styleFrom(
                backgroundColor: bg,
                foregroundColor: fg,
              ),
              icon: Icon(icon, size: compact ? 21 : 24),
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: TalkuColors.darkMutedInk,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
