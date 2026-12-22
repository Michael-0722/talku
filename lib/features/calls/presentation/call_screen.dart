import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/core/widgets/talku_avatar.dart';
import 'package:talku/features/calls/data/call_repository.dart';
import 'package:talku/features/calls/data/call_ring_service.dart';
import 'package:talku/features/calls/data/signaling_service.dart';
import 'package:talku/features/calls/data/webrtc_service.dart';
import 'package:talku/features/calls/presentation/active_call_overlay.dart';
import 'package:talku/services/push_callkit_service.dart';
import 'package:talku/services/supabase_service.dart';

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
  bool _offerSent = false;
  bool _offerReceived = false;
  bool _isConnected = false;
  bool _isClosing = false;
  Offset _pipOffset = const Offset(16, 72);

  bool get _isLive => SupabaseService.isReady && widget.partnerId != null;

  @override
  void initState() {
    super.initState();
    _activeCallId = widget.callId;
    if (widget.managedByOverlay) {
      ActiveCallController.instance.bindEndHandler(_endCall);
    }
    if (_isLive) {
      _statusText = widget.isCaller ? 'Calling...' : 'Connecting...';
      _startLiveCall();
    } else {
      _startTimer();
    }
    _syncOverlayState();
  }

  void _syncOverlayState() {
    if (!widget.managedByOverlay) return;
    ActiveCallController.instance.updateLiveInfo(
      formattedDuration: _formattedDuration,
      statusText: _statusText,
      isMuted: _isMuted,
      isVideoEnabled: _isVideoEnabled,
      remoteHasVideo: _remoteHasVideo,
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
    _isClosing = true;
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
        _setStatus('Reconnecting...');
        _webrtc.restartIce();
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
        _setStatus('Connection failed — retrying...');
        _webrtc.restartIce();
      } else if (state ==
          RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        _setStatus('Reconnecting...');
        _webrtc.restartIce();
      }
    };

    try {
      await _webrtc.initialize(isVideo: widget.isVideo);
      await _signaling.join(
        partnerId: partnerId,
        onSignal: _handleSignal,
      );

      if (widget.isCaller) {
        _activeCallId ??= await _callRepo.createCall(
          calleeId: partnerId,
          isVideo: widget.isVideo,
        );
        unawaited(_ringService.startRingback());
        if (_activeCallId != null) {
          _callStatusChannel = _callRepo.subscribeCallStatus(
            callId: _activeCallId!,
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
        _setStatus('Connecting...');
        if (_activeCallId != null) {
          _callStatusChannel = _callRepo.subscribeCallStatus(
            callId: _activeCallId!,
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
    _isConnected = true;
    _ringTimeoutTimer?.cancel();
    _acceptRetryTimer?.cancel();
    unawaited(_ringService.stop());
    _setStatus(widget.isVideo ? 'Connected · Video' : 'Connected · HD Audio');
    if (_timer == null || !_timer!.isActive) {
      _startTimer();
    }
    if (_activeCallId != null) {
      _callRepo.updateCallStatus(callId: _activeCallId!, status: 'active');
    }
  }

  Future<void> _sendOffer() async {
    if (_offerSent || _isClosing) return;
    _offerSent = true;
    _ringTimeoutTimer?.cancel();
    unawaited(_ringService.stop());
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
    }
    unawaited(_ringService.dispose());
    _callStatusChannel?.unsubscribe();
    _signaling.leave();
    _webrtc.dispose();
    super.dispose();
  }

  String get _formattedDuration {
    final mins = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _endCall() async {
    if (_isClosing) return;
    final wasAnswered = _isConnected || _offerSent || !widget.isCaller;
    final finalStatus = wasAnswered ? 'ended' : 'missed';
    final resultLabel = wasAnswered ? _formattedDuration : 'Missed';
    unawaited(_ringService.stop());
    if (_isLive) {
      await _signaling.send('hangup', {'call_id': _activeCallId});
      if (_activeCallId != null) {
        await _callRepo.updateCallStatus(
          callId: _activeCallId!,
          status: finalStatus,
        );
      }
      await PushCallkitService.endAllCalls();
    }
    if (mounted) _closeWithResult(resultLabel);
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = Scaffold(
      backgroundColor: TalkuColors.darkCanvas,
      body: SafeArea(
        child: Stack(
          children: [
            // Keep remote RTCVideoView mounted for audio playback on Web / iOS Safari
            // even in audio-only calls (browsers silence unmounted remote audio tracks).
            if (_isLive && !(_isVideoEnabled && _remoteHasVideo))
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

            // Full-bleed video or clean iOS/Signal audio layout
            if (_isVideoEnabled && _isLive && _remoteHasVideo)
              Positioned.fill(
                child: RTCVideoView(
                  _webrtc.remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              )
            else
              Positioned.fill(
                child: Column(
                  children: [
                    const SizedBox(height: 52),
                    Text(
                      widget.partnerName,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        color: TalkuColors.darkPrimaryInk,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Text(
                        _elapsedSeconds > 0
                            ? '$_statusText · $_formattedDuration'
                            : _statusText,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14.5,
                          color: TalkuColors.darkMutedInk,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const Spacer(),
                    TalkuAvatar(name: widget.partnerName, radius: 56),
                    const Spacer(flex: 2),
                  ],
                ),
              ),

            // Top overlay timer when live remote video is visible
            if (_isVideoEnabled && _isLive && _remoteHasVideo)
              Positioned(
                top: 16,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${widget.partnerName} · $_formattedDuration',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),

            // Draggable Local PiP preview
            if (_isVideoEnabled)
              Positioned(
                right: _pipOffset.dx,
                top: _pipOffset.dy,
                child: GestureDetector(
                  onPanUpdate: (details) {
                    setState(() {
                      _pipOffset = Offset(
                        (_pipOffset.dx - details.delta.dx).clamp(16, 240),
                        (_pipOffset.dy + details.delta.dy).clamp(64, 460),
                      );
                    });
                  },
                  child: Container(
                    width: 104,
                    height: 148,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: TalkuColors.darkSubtleSurface,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x52000000),
                          offset: Offset(0, 6),
                          blurRadius: 16,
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
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: GestureDetector(
                            onTap: () {
                              setState(() => _isFrontCamera = !_isFrontCamera);
                              if (_isLive) _webrtc.switchCamera();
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
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Clean unboxed native call controls at bottom (like FaceTime / Signal)
            Positioned(
              left: 24,
              right: 24,
              bottom: 36,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallControlButton(
                    icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    label: _isMuted ? 'Unmute' : 'Mute',
                    isActive: _isMuted,
                    onTap: () {
                      setState(() => _isMuted = !_isMuted);
                      if (_isLive) _webrtc.setMuted(_isMuted);
                      _syncOverlayState();
                    },
                  ),
                  _CallControlButton(
                    icon: _isSpeaker
                        ? Icons.volume_up_rounded
                        : Icons.hearing_rounded,
                    label: 'Speaker',
                    isActive: _isSpeaker,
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
                    onTap: () {
                      setState(() => _isVideoEnabled = !_isVideoEnabled);
                      if (_isLive) _webrtc.setVideoEnabled(_isVideoEnabled);
                      _syncOverlayState();
                    },
                  ),
                  _CallControlButton(
                    icon: Icons.call_end_rounded,
                    label: 'End',
                    isDestructive: true,
                    onTap: _endCall,
                  ),
                ],
              ),
            ),
          ],
        ),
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
}

class _CallControlButton extends StatelessWidget {
  const _CallControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isActive = false,
    this.isDestructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isActive;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final bg = isDestructive
        ? TalkuColors.coralRed
        : (isActive ? Colors.white : Colors.white.withValues(alpha: 0.14));
    final fg = isDestructive
        ? Colors.white
        : (isActive ? TalkuColors.pineCharcoal : Colors.white);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 58,
          height: 58,
          child: IconButton(
            onPressed: onTap,
            style: IconButton.styleFrom(backgroundColor: bg, foregroundColor: fg),
            icon: Icon(icon, size: 24),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: TalkuColors.darkMutedInk,
          ),
        ),
      ],
    );
  }
}
