enum SharedAlbumRole {
  owner,
  editor,
  viewer;

  static SharedAlbumRole parse(Object? value) => switch (value) {
    'owner' => owner,
    'editor' => editor,
    _ => viewer,
  };
}

enum SharedMediaType {
  image,
  video;

  static SharedMediaType parse(Object? value) =>
      value == 'video' ? video : image;
}

final class SharedAlbum {
  const SharedAlbum({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.description,
    required this.createdAt,
    required this.updatedAt,
    this.coverMediaId,
  });

  factory SharedAlbum.fromJson(Map<String, dynamic> json) => SharedAlbum(
    id: json['id'] as String,
    ownerId: json['owner_id'] as String,
    title: json['title'] as String,
    description: json['description'] as String? ?? '',
    coverMediaId: json['cover_media_id'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  final String id;
  final String ownerId;
  final String title;
  final String description;
  final String? coverMediaId;
  final DateTime createdAt;
  final DateTime updatedAt;

  SharedAlbum copyWith({
    String? title,
    String? description,
    String? coverMediaId,
    bool clearCover = false,
    DateTime? updatedAt,
  }) => SharedAlbum(
    id: id,
    ownerId: ownerId,
    title: title ?? this.title,
    description: description ?? this.description,
    coverMediaId: clearCover ? null : (coverMediaId ?? this.coverMediaId),
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

final class SharedAlbumMembership {
  const SharedAlbumMembership({
    required this.albumId,
    required this.userId,
    required this.role,
    required this.joinedAt,
  });

  factory SharedAlbumMembership.fromJson(Map<String, dynamic> json) =>
      SharedAlbumMembership(
        albumId: json['album_id'] as String,
        userId: json['user_id'] as String,
        role: SharedAlbumRole.parse(json['role']),
        joinedAt: DateTime.parse(json['joined_at'] as String),
      );

  final String albumId;
  final String userId;
  final SharedAlbumRole role;
  final DateTime joinedAt;
}

final class SharedAlbumMember {
  const SharedAlbumMember({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.joinedAt,
  });

  final String userId;
  final String displayName;
  final SharedAlbumRole role;
  final DateTime joinedAt;
}

final class SharedMedia {
  const SharedMedia({
    required this.id,
    required this.albumId,
    required this.uploaderId,
    required this.type,
    required this.originalName,
    required this.mimeType,
    required this.storagePath,
    required this.width,
    required this.height,
    required this.byteSize,
    required this.createdAt,
    this.previewPath,
    this.previewMimeType,
    this.previewByteSize,
    this.durationMs,
    this.takenAt,
    this.checksumSha256,
  });

  factory SharedMedia.fromJson(Map<String, dynamic> json) => SharedMedia(
    id: json['id'] as String,
    albumId: json['album_id'] as String,
    uploaderId: json['uploader_id'] as String,
    type: SharedMediaType.parse(json['media_type']),
    originalName: json['original_name'] as String,
    mimeType: json['mime_type'] as String,
    storagePath: json['storage_path'] as String,
    previewPath: json['preview_path'] as String?,
    previewMimeType: json['preview_mime_type'] as String?,
    previewByteSize: (json['preview_byte_size'] as num?)?.toInt(),
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
    durationMs: (json['duration_ms'] as num?)?.toInt(),
    takenAt: DateTime.tryParse(json['taken_at'] as String? ?? ''),
    checksumSha256: json['checksum_sha256'] as String?,
    byteSize: (json['byte_size'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.parse(json['created_at'] as String),
  );

  final String id;
  final String albumId;
  final String uploaderId;
  final SharedMediaType type;
  final String originalName;
  final String mimeType;
  final String storagePath;
  final String? previewPath;
  final String? previewMimeType;
  final int? previewByteSize;
  final int width;
  final int height;
  final int? durationMs;
  final DateTime? takenAt;
  final String? checksumSha256;
  final int byteSize;
  final DateTime createdAt;
}

final class SharedAlbumInvite {
  const SharedAlbumInvite({required this.token, required this.expiresAt});

  factory SharedAlbumInvite.fromJson(Map<String, dynamic> json) =>
      SharedAlbumInvite(
        token: json['token'] as String,
        expiresAt: DateTime.parse(json['expires_at'] as String),
      );

  final String token;
  final DateTime expiresAt;
}

final class SharedMediaUpload {
  const SharedMediaUpload({
    required this.albumId,
    required this.originalPath,
    required this.originalName,
    required this.mimeType,
    required this.type,
    required this.width,
    required this.height,
    this.previewPath,
    this.previewMimeType = 'image/jpeg',
    this.durationMs,
    this.takenAt,
  });

  final String albumId;
  final String originalPath;
  final String originalName;
  final String mimeType;
  final SharedMediaType type;
  final int width;
  final int height;
  final String? previewPath;
  final String previewMimeType;
  final int? durationMs;
  final DateTime? takenAt;
}
