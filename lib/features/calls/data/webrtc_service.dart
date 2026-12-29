import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:talku/core/config/env_config.dart';

/// Manages peer-to-peer audio/video calls with `flutter_webrtc`,
/// Google STUN + Open Relay TURN, and early ICE candidate buffering.
class WebRtcService {
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();

  final List<RTCIceCandidate> _pendingCandidates = [];
  bool _remoteDescriptionSet = false;
  bool _initializedRenderers = false;

  void Function(RTCIceCandidate candidate)? onIceCandidate;
  void Function(RTCPeerConnectionState state)? onConnectionState;
  void Function(RTCIceConnectionState state)? onIceConnectionState;
  void Function()? onRemoteStream;

  Map<String, dynamic> get _iceConfiguration {
    final iceServers = <Map<String, dynamic>>[
      {'urls': EnvConfig.stunUrl},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ];
    if (EnvConfig.turnUrl.isNotEmpty) {
      iceServers.add({
        'urls': EnvConfig.turnUrl,
        if (EnvConfig.turnUsername.isNotEmpty)
          'username': EnvConfig.turnUsername,
        if (EnvConfig.turnCredential.isNotEmpty)
          'credential': EnvConfig.turnCredential,
      });
    }
    return {
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    };
  }

  Future<void> initialize({required bool isVideo}) async {
    if (!_initializedRenderers) {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      _initializedRenderers = true;
    }

    _peerConnection = await createPeerConnection(_iceConfiguration);

    _peerConnection!.onIceCandidate = (candidate) {
      if (candidate.candidate != null) {
        onIceCandidate?.call(candidate);
      }
    };

    _peerConnection!.onConnectionState = (state) {
      debugPrint('Talku WebRTC connectionState: $state');
      onConnectionState?.call(state);
    };

    _peerConnection!.onIceConnectionState = (state) {
      debugPrint('Talku WebRTC iceConnectionState: $state');
      onIceConnectionState?.call(state);
    };

    _peerConnection!.onTrack = (event) async {
      debugPrint('Talku WebRTC onTrack: ${event.track.kind}');
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams.first;
      } else {
        final stream = await createLocalMediaStream('remote');
        await stream.addTrack(event.track);
        remoteRenderer.srcObject = stream;
      }
      if (event.track.kind == 'video') {
        onRemoteStream?.call();
      }
    };

    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': isVideo
          ? {'facingMode': 'user', 'width': 640, 'height': 480}
          : false,
    });

    for (final track in _localStream!.getTracks()) {
      track.enabled = true;
      await _peerConnection!.addTrack(track, _localStream!);
    }

    localRenderer.srcObject = _localStream;
    if (!kIsWeb) {
      try {
        await Helper.setSpeakerphoneOn(isVideo);
      } catch (_) {
        // Desktop/some emulators may not support speakerphone routing.
      }
    }
  }

  Future<RTCSessionDescription> createOffer() async {
    final offer = await _peerConnection!.createOffer();
    await _peerConnection!.setLocalDescription(offer);
    return offer;
  }

  Future<RTCSessionDescription> createAnswer() async {
    final answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
    return answer;
  }

  Future<void> setRemoteDescription(RTCSessionDescription description) async {
    await _peerConnection!.setRemoteDescription(description);
    _remoteDescriptionSet = true;
    for (final candidate in _pendingCandidates) {
      await _peerConnection!.addCandidate(candidate);
    }
    _pendingCandidates.clear();
  }

  Future<void> addIceCandidate(RTCIceCandidate candidate) async {
    if (_remoteDescriptionSet && _peerConnection != null) {
      await _peerConnection!.addCandidate(candidate);
    } else {
      _pendingCandidates.add(candidate);
    }
  }

  Future<void> restartIce() async {
    final pc = _peerConnection;
    if (pc == null) return;
    await pc.restartIce();
  }

  bool get hasVideoTrack =>
      (_localStream?.getVideoTracks().isNotEmpty ?? false);

  void setMuted(bool muted) {
    final audioTracks = _localStream?.getAudioTracks() ?? [];
    for (final track in audioTracks) {
      track.enabled = !muted;
    }
  }

  /// Re-asserts local microphone enablement and mobile speaker routing
  /// after ringtone/ringback audio focus is released.
  Future<void> ensureAudioActive({
    required bool muted,
    required bool speakerOn,
  }) async {
    setMuted(muted);
    if (!kIsWeb) {
      try {
        await Helper.setSpeakerphoneOn(speakerOn);
      } catch (_) {}
    }
  }

  void setVideoEnabled(bool enabled) {
    final videoTracks = _localStream?.getVideoTracks() ?? [];
    for (final track in videoTracks) {
      track.enabled = enabled;
    }
  }

  Future<void> setSpeaker(bool speakerOn) async {
    if (kIsWeb) return;
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
  }

  Future<void> switchCamera() async {
    final videoTracks = _localStream?.getVideoTracks() ?? [];
    if (videoTracks.isNotEmpty) {
      try {
        await Helper.switchCamera(videoTracks.first);
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    _pendingCandidates.clear();
    _remoteDescriptionSet = false;
    final tracks = _localStream?.getTracks() ?? [];
    for (final track in tracks) {
      await track.stop();
    }
    await _localStream?.dispose();
    await _peerConnection?.close();
    await _peerConnection?.dispose();
    _localStream = null;
    _peerConnection = null;
    if (_initializedRenderers) {
      await localRenderer.dispose();
      await remoteRenderer.dispose();
      _initializedRenderers = false;
    }
  }
}
