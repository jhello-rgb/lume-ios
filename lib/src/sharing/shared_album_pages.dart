import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../gallery_controller.dart';
import '../photo_widgets.dart';
import 'shared_album_api.dart';
import 'shared_album_models.dart';
import 'shared_albums_controller.dart';

Future<SharedAlbum?> showSharedAlbumPicker(
  BuildContext context, {
  required SharedAlbumsController controller,
  required LumeGalleryController galleryController,
}) async {
  if (!controller.isSignedIn || controller.albums.isEmpty) {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SharedAlbumsPage(
          controller: controller,
          galleryController: galleryController,
        ),
      ),
    );
    if (!context.mounted ||
        !controller.isSignedIn ||
        controller.albums.isEmpty) {
      return null;
    }
  }
  final editable = controller.albums
      .where((album) => controller.canEdit(album.id))
      .toList(growable: false);
  if (editable.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tes albums actuels sont disponibles en lecture uniquement.',
          ),
        ),
      );
    }
    return null;
  }
  return showModalBottomSheet<SharedAlbum>(
    context: context,
    backgroundColor: const Color(0xFF1B1D24),
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Text(
                'Ajouter à un album partagé',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * .55,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: editable.length,
                itemBuilder: (_, index) {
                  final album = editable[index];
                  final count = controller.mediaFor(album.id).length;
                  return ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: lumeAccent,
                      foregroundColor: Color(0xFF11150C),
                      child: Icon(Icons.cloud_upload_outlined),
                    ),
                    title: Text(album.title),
                    subtitle: Text(count == 1 ? '1 média' : '$count médias'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(sheetContext).pop(album),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SharedAlbumsEntryCard extends StatelessWidget {
  const SharedAlbumsEntryCard({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final SharedAlbumsController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final pending = controller.pendingInviteToken != null;
      final subtitle = !controller.isEnabled
          ? 'Le service cloud n’est pas configuré'
          : pending
          ? 'Une invitation t’attend'
          : !controller.isSignedIn
          ? 'Crée un compte pour partager en qualité originale'
          : controller.albums.isEmpty
          ? 'Crée ton premier album avec tes proches'
          : controller.albums.length == 1
          ? '1 album synchronisé'
          : '${controller.albums.length} albums synchronisés';
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(25),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Ink(
            height: 126,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(25),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color(0xFF1D342C),
                  Color(0xFF20203A),
                  Color(0xFF171920),
                ],
              ),
              border: Border.all(color: const Color(0x445CE6B8)),
            ),
            child: Stack(
              children: <Widget>[
                Positioned(
                  right: -20,
                  top: -35,
                  child: Icon(
                    Icons.group_rounded,
                    size: 156,
                    color: Colors.white.withValues(alpha: .035),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: <Color>[lumeAccent, Color(0xFF5CE6B8)],
                          ),
                          borderRadius: BorderRadius.circular(19),
                          boxShadow: const <BoxShadow>[
                            BoxShadow(color: Color(0x335CE6B8), blurRadius: 18),
                          ],
                        ),
                        child: const Icon(
                          Icons.photo_library_rounded,
                          color: Color(0xFF11150C),
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 17),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                const Flexible(
                                  child: Text(
                                    'Albums partagés',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                if (pending) ...<Widget>[
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: const BoxDecoration(
                                      color: lumeAccent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12.5,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        color: Color(0xFF5CE6B8),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class SharedAlbumsPage extends StatefulWidget {
  const SharedAlbumsPage({
    super.key,
    required this.controller,
    required this.galleryController,
  });

  final SharedAlbumsController controller;
  final LumeGalleryController galleryController;

  @override
  State<SharedAlbumsPage> createState() => _SharedAlbumsPageState();
}

class _SharedAlbumsPageState extends State<SharedAlbumsPage> {
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.isSignedIn) unawaited(widget.controller.refresh());
  }

  Future<void> _createAlbum() async {
    final draft = await showDialog<_AlbumDraft>(
      context: context,
      builder: (_) => const _AlbumEditorDialog(),
    );
    if (draft == null || !mounted) return;
    try {
      final album = await widget.controller.createAlbum(
        title: draft.title,
        description: draft.description,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SharedAlbumDetailPage(
            albumId: album.id,
            controller: widget.controller,
            galleryController: widget.galleryController,
          ),
        ),
      );
    } catch (exception) {
      _message(widget.controller.error ?? _errorText(exception));
    }
  }

  Future<void> _join([String? token]) async {
    if (_joining) return;
    var raw = token ?? widget.controller.pendingInviteToken;
    raw ??= await _showJoinDialog(context);
    if (raw == null || !mounted) return;
    setState(() => _joining = true);
    try {
      final albumId = await widget.controller.joinPendingInvite(raw);
      if (!mounted) return;
      _message('Album ajouté à ta bibliothèque.');
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SharedAlbumDetailPage(
            albumId: albumId,
            controller: widget.controller,
            galleryController: widget.galleryController,
          ),
        ),
      );
    } catch (exception) {
      _message(_errorText(exception));
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final shared = widget.controller;
      return Scaffold(
        backgroundColor: lumeBackground,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          title: const Text(
            'Albums partagés',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          actions: <Widget>[
            if (shared.isSignedIn)
              IconButton(
                tooltip: 'Mon compte',
                onPressed: () => _showAccountSheet(context, shared),
                icon: const Icon(Icons.account_circle_outlined),
              ),
          ],
        ),
        body: !shared.isEnabled
            ? const _SharedServiceUnavailable()
            : !shared.isSignedIn
            ? SharedAuthPane(controller: shared)
            : RefreshIndicator(
                color: const Color(0xFF11150C),
                backgroundColor: lumeAccent,
                onRefresh: shared.refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                  children: <Widget>[
                    if (shared.pendingInviteToken != null)
                      _PendingInviteCard(
                        joining: _joining,
                        onJoin: _join,
                        onDismiss: shared.clearPendingInvite,
                      ),
                    _SharedHero(onCreate: _createAlbum, onJoin: () => _join()),
                    const SizedBox(height: 28),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Tes albums',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        if (shared.refreshing)
                          const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: lumeAccent,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'Privés, synchronisés et accessibles uniquement aux invités.',
                      style: TextStyle(color: Colors.white38, fontSize: 12.5),
                    ),
                    const SizedBox(height: 16),
                    if (shared.error != null && shared.albums.isEmpty)
                      _SharedInlineError(
                        message: shared.error!,
                        onRetry: shared.refresh,
                      )
                    else if (shared.albums.isEmpty && !shared.refreshing)
                      _EmptySharedAlbums(onCreate: _createAlbum)
                    else
                      ...shared.albums.map(
                        (album) => Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _SharedAlbumCard(
                            album: album,
                            controller: shared,
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) => SharedAlbumDetailPage(
                                  albumId: album.id,
                                  controller: shared,
                                  galleryController: widget.galleryController,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      );
    },
  );
}

class SharedAuthPane extends StatefulWidget {
  const SharedAuthPane({super.key, required this.controller});

  final SharedAlbumsController controller;

  @override
  State<SharedAuthPane> createState() => _SharedAuthPaneState();
}

class _SharedAuthPaneState extends State<SharedAuthPane> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _creating = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_email.text.trim().isEmpty || _password.text.length < 8) {
      _message('Entre un e-mail valide et un mot de passe de 8 caractères.');
      return;
    }
    if (_creating && _name.text.trim().isEmpty) {
      _message('Choisis le nom visible par tes proches.');
      return;
    }
    try {
      if (_creating) {
        final result = await widget.controller.signUp(
          name: _name.text,
          email: _email.text,
          password: _password.text,
        );
        if (result == SharedSignUpResult.emailConfirmationRequired && mounted) {
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: const Color(0xFF202229),
              icon: const Icon(
                Icons.mark_email_read_outlined,
                color: lumeAccent,
              ),
              title: const Text('Vérifie tes e-mails'),
              content: Text(
                'Un lien de confirmation a été envoyé à ${_email.text.trim()}. '
                'Ouvre-le puis reviens dans Lume.',
              ),
              actions: <Widget>[
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Compris'),
                ),
              ],
            ),
          );
          if (mounted) setState(() => _creating = false);
        }
      } else {
        await widget.controller.signIn(
          email: _email.text,
          password: _password.text,
        );
      }
    } catch (exception) {
      _message(widget.controller.error ?? _errorText(exception));
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(24, 22, 24, 80),
    children: <Widget>[
      Center(
        child: Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: <Color>[lumeAccent, Color(0xFF5CE6B8)],
            ),
            borderRadius: BorderRadius.circular(27),
            boxShadow: const <BoxShadow>[
              BoxShadow(color: Color(0x335CE6B8), blurRadius: 32),
            ],
          ),
          child: const Icon(
            Icons.group_rounded,
            color: Color(0xFF11150C),
            size: 39,
          ),
        ),
      ),
      const SizedBox(height: 24),
      Text(
        _creating ? 'Créer ton compte Lume' : 'Retrouve tes albums',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 9),
      Text(
        widget.controller.pendingInviteToken == null
            ? 'Tes photos restent privées et sont envoyées sans perte de qualité.'
            : 'Connecte-toi pour accepter l’invitation qui t’attend.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white54, height: 1.45),
      ),
      const SizedBox(height: 30),
      if (_creating) ...<Widget>[
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          autofillHints: const <String>[AutofillHints.name],
          decoration: const InputDecoration(
            labelText: 'Ton prénom ou surnom',
            prefixIcon: Icon(Icons.person_outline_rounded),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 13),
      ],
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        autofillHints: const <String>[AutofillHints.email],
        decoration: const InputDecoration(
          labelText: 'Adresse e-mail',
          prefixIcon: Icon(Icons.alternate_email_rounded),
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 13),
      TextField(
        controller: _password,
        obscureText: _obscure,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: <String>[
          _creating ? AutofillHints.newPassword : AutofillHints.password,
        ],
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: 'Mot de passe',
          prefixIcon: const Icon(Icons.lock_outline_rounded),
          suffixIcon: IconButton(
            onPressed: () => setState(() => _obscure = !_obscure),
            icon: Icon(
              _obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 20),
      FilledButton.icon(
        onPressed: widget.controller.authenticating ? null : _submit,
        icon: widget.controller.authenticating
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                _creating
                    ? Icons.person_add_alt_1_rounded
                    : Icons.login_rounded,
              ),
        label: Text(_creating ? 'Créer le compte' : 'Se connecter'),
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
        ),
      ),
      const SizedBox(height: 10),
      TextButton(
        onPressed: widget.controller.authenticating
            ? null
            : () => setState(() => _creating = !_creating),
        child: Text(
          _creating
              ? 'J’ai déjà un compte'
              : 'Nouveau sur Lume ? Créer un compte',
        ),
      ),
      const SizedBox(height: 18),
      const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(Icons.lock_rounded, color: Colors.white30, size: 15),
          SizedBox(width: 7),
          Flexible(
            child: Text(
              'Albums privés · Accès réservé aux membres',
              style: TextStyle(color: Colors.white30, fontSize: 12),
            ),
          ),
        ],
      ),
    ],
  );
}

class SharedAlbumDetailPage extends StatefulWidget {
  const SharedAlbumDetailPage({
    super.key,
    required this.albumId,
    required this.controller,
    required this.galleryController,
  });

  final String albumId;
  final SharedAlbumsController controller;
  final LumeGalleryController galleryController;

  @override
  State<SharedAlbumDetailPage> createState() => _SharedAlbumDetailPageState();
}

class _SharedAlbumDetailPageState extends State<SharedAlbumDetailPage> {
  bool _loading = true;
  final Set<String> _selected = <String>{};

  SharedAlbum? get _album {
    for (final album in widget.controller.albums) {
      if (album.id == widget.albumId) return album;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await widget.controller.loadAlbum(widget.albumId);
    } catch (exception) {
      _message(_errorText(exception));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addPhotos() async {
    if (widget.controller.uploading) return;
    final assets = await Navigator.of(context).push<List<AssetEntity>>(
      MaterialPageRoute<List<AssetEntity>>(
        builder: (_) => SharedAlbumPhotoPickerPage(
          galleryController: widget.galleryController,
        ),
      ),
    );
    if (assets == null || assets.isEmpty || !mounted) return;
    try {
      final result = await widget.controller.uploadAssets(
        widget.albumId,
        assets,
      );
      if (!mounted) return;
      final failed = result.failed.length;
      _message(
        failed == 0
            ? (result.uploaded == 1
                  ? 'Photo ajoutée en qualité originale.'
                  : '${result.uploaded} médias ajoutés en qualité originale.')
            : '${result.uploaded} ajoutés · $failed non pris en charge.',
      );
    } catch (exception) {
      _message(_errorText(exception));
    }
  }

  Future<void> _invite() async {
    final album = _album;
    if (album == null) return;
    final role = await showModalBottomSheet<SharedAlbumRole>(
      context: context,
      backgroundColor: const Color(0xFF1B1D24),
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: Text(
                  'Inviter un proche',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: lumeAccent,
                  foregroundColor: Color(0xFF11150C),
                  child: Icon(Icons.add_a_photo_outlined),
                ),
                title: const Text('Peut ajouter des photos'),
                subtitle: const Text(
                  'Idéal pour un voyage ou une soirée à plusieurs',
                ),
                onTap: () =>
                    Navigator.of(sheetContext).pop(SharedAlbumRole.editor),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF2B2E38),
                  foregroundColor: Colors.white,
                  child: Icon(Icons.visibility_outlined),
                ),
                title: const Text('Consultation uniquement'),
                subtitle: const Text(
                  'La personne peut voir et télécharger les originaux',
                ),
                onTap: () =>
                    Navigator.of(sheetContext).pop(SharedAlbumRole.viewer),
              ),
            ],
          ),
        ),
      ),
    );
    if (role == null || !mounted) return;
    try {
      final invite = await widget.controller.createInvite(album, role: role);
      if (!mounted) return;
      await _showInviteSheet(context, widget.controller, album, invite);
    } catch (exception) {
      _message(_errorText(exception));
    }
  }

  Future<void> _manageMembers() async {
    final album = _album;
    if (album == null) return;
    await _showMembersSheet(context, widget.controller, album);
  }

  Future<void> _editAlbum() async {
    final album = _album;
    if (album == null) return;
    final draft = await showDialog<_AlbumDraft>(
      context: context,
      builder: (_) => _AlbumEditorDialog(album: album),
    );
    if (draft == null) return;
    try {
      await widget.controller.updateAlbum(
        album.id,
        title: draft.title,
        description: draft.description,
      );
    } catch (exception) {
      _message(_errorText(exception));
    }
  }

  Future<void> _deleteOrLeave() async {
    final album = _album;
    if (album == null) return;
    final owner = widget.controller.owns(album.id);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: Text(owner ? 'Supprimer cet album ?' : 'Quitter cet album ?'),
        content: Text(
          owner
              ? 'L’album et ses copies cloud seront définitivement supprimés. Les originaux sur les téléphones resteront intacts.'
              : 'Tu perdras l’accès aux photos partagées. Les fichiers déjà téléchargés resteront sur ton téléphone.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF7E8A),
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(owner ? 'Supprimer' : 'Quitter'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      if (owner) {
        await widget.controller.deleteAlbum(album.id);
      } else {
        await widget.controller.leaveAlbum(album.id);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (exception) {
      _message(_errorText(exception));
    }
  }

  Future<void> _downloadSelected() async {
    final media = widget.controller
        .mediaFor(widget.albumId)
        .where((item) => _selected.contains(item.id))
        .toList();
    if (media.isEmpty) return;
    var saved = 0;
    for (final item in media) {
      try {
        if (await widget.controller.saveToDevice(item)) saved += 1;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _selected.clear());
    _message(
      saved == 1 ? 'Original enregistré.' : '$saved originaux enregistrés.',
    );
  }

  Future<void> _deleteSelected() async {
    final media = widget.controller
        .mediaFor(widget.albumId)
        .where((item) => _selected.contains(item.id))
        .toList();
    if (media.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: Text(
          media.length == 1
              ? 'Retirer ce média de l’album ?'
              : 'Retirer ${media.length} médias ?',
        ),
        content: const Text(
          'Les originaux présents sur les téléphones ne seront pas supprimés.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    var removed = 0;
    for (final item in media) {
      try {
        await widget.controller.deleteMedia(item);
        removed += 1;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _selected.clear());
    _message(
      removed == media.length
          ? (removed == 1 ? 'Média retiré.' : '$removed médias retirés.')
          : '$removed sur ${media.length} retirés.',
    );
  }

  Future<void> _setCover(SharedMedia media) async {
    try {
      await widget.controller.updateAlbum(
        widget.albumId,
        coverMediaId: media.id,
      );
      _message('Nouvelle couverture enregistrée.');
    } catch (exception) {
      _message(_errorText(exception));
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final album = _album;
      if (album == null) {
        return const Scaffold(
          backgroundColor: lumeBackground,
          body: Center(child: Text('Cet album n’est plus disponible.')),
        );
      }
      final media = widget.controller.mediaFor(album.id);
      final members = widget.controller.membersFor(album.id);
      final canEdit = widget.controller.canEdit(album.id);
      final selectedMode = _selected.isNotEmpty;
      final cover = media.cast<SharedMedia?>().firstWhere(
        (item) => item?.id == album.coverMediaId,
        orElse: () => media.firstOrNull,
      );
      return PopScope<void>(
        canPop: !selectedMode,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && selectedMode) setState(() => _selected.clear());
        },
        child: Scaffold(
          backgroundColor: lumeBackground,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            title: Text(
              selectedMode ? '${_selected.length} sélectionnés' : album.title,
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            leading: selectedMode
                ? IconButton(
                    onPressed: () => setState(() => _selected.clear()),
                    icon: const Icon(Icons.close_rounded),
                  )
                : null,
            actions: selectedMode
                ? <Widget>[
                    IconButton(
                      tooltip: 'Télécharger les originaux',
                      onPressed: _downloadSelected,
                      icon: const Icon(Icons.download_rounded),
                    ),
                    if (canEdit)
                      IconButton(
                        tooltip: 'Retirer de l’album',
                        onPressed: _deleteSelected,
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                  ]
                : <Widget>[
                    IconButton(
                      tooltip: 'Membres',
                      onPressed: _manageMembers,
                      icon: const Icon(Icons.group_outlined),
                    ),
                    if (widget.controller.owns(album.id))
                      IconButton(
                        tooltip: 'Inviter',
                        onPressed: _invite,
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                      ),
                    PopupMenuButton<String>(
                      color: const Color(0xFF24262E),
                      onSelected: (value) {
                        if (value == 'edit') _editAlbum();
                        if (value == 'leave') _deleteOrLeave();
                      },
                      itemBuilder: (_) => <PopupMenuEntry<String>>[
                        if (canEdit)
                          const PopupMenuItem<String>(
                            value: 'edit',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.edit_outlined),
                              title: Text('Modifier l’album'),
                            ),
                          ),
                        PopupMenuItem<String>(
                          value: 'leave',
                          child: ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.delete_forever_outlined,
                              color: Color(0xFFFF8793),
                            ),
                            title: Text(
                              widget.controller.owns(album.id)
                                  ? 'Supprimer l’album'
                                  : 'Quitter l’album',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
          ),
          floatingActionButton: canEdit && !selectedMode
              ? FloatingActionButton.extended(
                  onPressed: widget.controller.uploading ? null : _addPhotos,
                  backgroundColor: lumeAccent,
                  foregroundColor: const Color(0xFF11150C),
                  icon: const Icon(Icons.add_photo_alternate_rounded),
                  label: const Text('Ajouter'),
                )
              : null,
          body: RefreshIndicator(
            color: const Color(0xFF11150C),
            backgroundColor: lumeAccent,
            onRefresh: _load,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: _SharedAlbumHeader(
                    album: album,
                    cover: cover,
                    controller: widget.controller,
                    memberCount: members.length,
                    mediaCount: media.length,
                  ),
                ),
                if (widget.controller.uploading)
                  SliverToBoxAdapter(
                    child: _UploadProgressCard(controller: widget.controller),
                  ),
                if (_loading)
                  const SliverFillRemaining(
                    child: Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: lumeAccent,
                      ),
                    ),
                  )
                else if (media.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptySharedAlbum(
                      canAdd: canEdit,
                      onAdd: _addPhotos,
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(5, 4, 5, 120),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 4,
                            mainAxisSpacing: 4,
                          ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final item = media[index];
                        final selected = _selected.contains(item.id);
                        return SharedMediaTile(
                          media: item,
                          controller: widget.controller,
                          selected: selected,
                          selectionMode: selectedMode,
                          onLongPress: () {
                            HapticFeedback.mediumImpact();
                            setState(() => _selected.add(item.id));
                          },
                          onTap: () {
                            if (selectedMode) {
                              setState(() {
                                if (!_selected.remove(item.id)) {
                                  _selected.add(item.id);
                                }
                              });
                              return;
                            }
                            Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) => SharedMediaViewerPage(
                                  media: media,
                                  initialIndex: index,
                                  controller: widget.controller,
                                ),
                              ),
                            );
                          },
                          onSetCover: canEdit ? () => _setCover(item) : null,
                        );
                      }, childCount: media.length),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class SharedAlbumPhotoPickerPage extends StatefulWidget {
  const SharedAlbumPhotoPickerPage({
    super.key,
    required this.galleryController,
  });

  final LumeGalleryController galleryController;

  @override
  State<SharedAlbumPhotoPickerPage> createState() =>
      _SharedAlbumPhotoPickerPageState();
}

class _SharedAlbumPhotoPickerPageState
    extends State<SharedAlbumPhotoPickerPage> {
  final Set<String> _selected = <String>{};

  @override
  Widget build(BuildContext context) {
    final photos = widget.galleryController.photos;
    return Scaffold(
      backgroundColor: lumeBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _selected.isEmpty
              ? 'Ajouter des photos'
              : '${_selected.length} sélectionnés',
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _selected.isEmpty
                ? null
                : () => Navigator.of(context).pop(
                    photos
                        .where((photo) => _selected.contains(photo.id))
                        .toList(growable: false),
                  ),
            child: const Text('Ajouter'),
          ),
        ],
      ),
      body: GridView.builder(
        padding: const EdgeInsets.fromLTRB(5, 4, 5, 30),
        physics: const BouncingScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          crossAxisSpacing: 3,
          mainAxisSpacing: 3,
        ),
        itemCount: photos.length,
        itemBuilder: (_, index) {
          final photo = photos[index];
          final selected = _selected.contains(photo.id);
          return PhotoThumbnail(
            asset: photo,
            heroEnabled: false,
            borderRadius: 7,
            selectionMode: true,
            selected: selected,
            onTap: () => setState(() {
              if (!_selected.remove(photo.id)) _selected.add(photo.id);
            }),
            onLongPress: () => setState(() => _selected.add(photo.id)),
          );
        },
      ),
    );
  }
}

class SharedMediaTile extends StatelessWidget {
  const SharedMediaTile({
    super.key,
    required this.media,
    required this.controller,
    required this.onTap,
    required this.onLongPress,
    required this.selected,
    required this.selectionMode,
    this.onSetCover,
  });

  final SharedMedia media;
  final SharedAlbumsController controller;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool selected;
  final bool selectionMode;
  final VoidCallback? onSetCover;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    onLongPress: onLongPress,
    child: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SharedMediaPreview(media: media, controller: controller),
        ),
        if (media.type == SharedMediaType.video)
          const Positioned(
            left: 7,
            bottom: 7,
            child: Icon(
              Icons.play_circle_fill_rounded,
              color: Colors.white,
              size: 21,
            ),
          ),
        if (selectionMode)
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: selected
                  ? lumeAccent.withValues(alpha: .16)
                  : Colors.black.withValues(alpha: .16),
              border: Border.all(
                color: selected ? lumeAccent : Colors.white38,
                width: selected ? 3 : 1,
              ),
            ),
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: selected ? lumeAccent : Colors.white,
                  size: 24,
                ),
              ),
            ),
          ),
        if (!selectionMode && onSetCover != null)
          Positioned(
            right: 2,
            top: 2,
            child: PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.more_horiz_rounded,
                color: Colors.white,
                size: 20,
              ),
              color: const Color(0xFF24262E),
              onSelected: (_) => onSetCover?.call(),
              itemBuilder: (_) => const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'cover',
                  child: Text('Utiliser comme couverture'),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class SharedMediaPreview extends StatelessWidget {
  const SharedMediaPreview({
    super.key,
    required this.media,
    required this.controller,
    this.fit = BoxFit.cover,
  });

  final SharedMedia media;
  final SharedAlbumsController controller;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: controller.previewFor(media),
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      if (bytes != null && bytes.isNotEmpty) {
        return Image.memory(
          bytes,
          fit: fit,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        );
      }
      if (snapshot.hasError) {
        return const ColoredBox(
          color: Color(0xFF1A1C23),
          child: Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.white24),
          ),
        );
      }
      return const ColoredBox(
        color: Color(0xFF181A21),
        child: Center(
          child: SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 1.8,
              color: Colors.white24,
            ),
          ),
        ),
      );
    },
  );
}

class SharedMediaViewerPage extends StatefulWidget {
  const SharedMediaViewerPage({
    super.key,
    required this.media,
    required this.initialIndex,
    required this.controller,
  });

  final List<SharedMedia> media;
  final int initialIndex;
  final SharedAlbumsController controller;

  @override
  State<SharedMediaViewerPage> createState() => _SharedMediaViewerPageState();
}

class _SharedMediaViewerPageState extends State<SharedMediaViewerPage> {
  late final PageController _pageController;
  late int _index;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.controller.saveToDevice(widget.media[_index]);
      if (saved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Original enregistré dans Lume partagés.'),
          ),
        );
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_errorText(exception))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      title: Text(
        '${_index + 1} / ${widget.media.length}',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      actions: <Widget>[
        IconButton(
          tooltip: 'Télécharger en qualité originale',
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_rounded),
        ),
      ],
    ),
    body: PageView.builder(
      controller: _pageController,
      itemCount: widget.media.length,
      onPageChanged: (index) => setState(() => _index = index),
      itemBuilder: (_, index) => _SharedMediaPage(
        key: ValueKey<String>(widget.media[index].id),
        media: widget.media[index],
        controller: widget.controller,
      ),
    ),
  );
}

class _SharedMediaPage extends StatelessWidget {
  const _SharedMediaPage({
    super.key,
    required this.media,
    required this.controller,
  });

  final SharedMedia media;
  final SharedAlbumsController controller;

  @override
  Widget build(BuildContext context) {
    if (media.type == SharedMediaType.video) {
      return _SharedVideoPlayer(media: media, controller: controller);
    }
    return FutureBuilder<File>(
      future: controller.originalFor(media),
      builder: (context, snapshot) {
        final file = snapshot.data;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            SharedMediaPreview(
              media: media,
              controller: controller,
              fit: BoxFit.contain,
            ),
            if (file != null)
              InteractiveViewer(
                minScale: 1,
                maxScale: 5,
                child: Center(
                  child: Image.file(
                    file,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.high,
                  ),
                ),
              ),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 26,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0xCC171920),
                      borderRadius: BorderRadius.all(Radius.circular(30)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      child: Text('Qualité originale…'),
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

class _SharedVideoPlayer extends StatefulWidget {
  const _SharedVideoPlayer({required this.media, required this.controller});

  final SharedMedia media;
  final SharedAlbumsController controller;

  @override
  State<_SharedVideoPlayer> createState() => _SharedVideoPlayerState();
}

class _SharedVideoPlayerState extends State<_SharedVideoPlayer> {
  VideoPlayerController? _video;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final file = await widget.controller.originalFor(widget.media);
      final player = VideoPlayerController.file(file);
      await player.initialize();
      await player.play();
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() => _video = player);
    } catch (exception) {
      if (mounted) setState(() => _error = exception);
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _video;
    if (_error != null) {
      return Center(child: Text(_errorText(_error!)));
    }
    if (player == null) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          SharedMediaPreview(
            media: widget.media,
            controller: widget.controller,
            fit: BoxFit.contain,
          ),
          const Center(child: CircularProgressIndicator(color: lumeAccent)),
        ],
      );
    }
    return GestureDetector(
      onTap: () => setState(() {
        player.value.isPlaying ? player.pause() : player.play();
      }),
      child: Center(
        child: AspectRatio(
          aspectRatio: player.value.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              VideoPlayer(player),
              if (!player.value.isPlaying)
                const Center(
                  child: Icon(
                    Icons.play_circle_fill_rounded,
                    size: 72,
                    color: Colors.white,
                  ),
                ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12,
                child: VideoProgressIndicator(
                  player,
                  allowScrubbing: true,
                  colors: const VideoProgressColors(playedColor: lumeAccent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SharedAlbumHeader extends StatelessWidget {
  const _SharedAlbumHeader({
    required this.album,
    required this.cover,
    required this.controller,
    required this.memberCount,
    required this.mediaCount,
  });

  final SharedAlbum album;
  final SharedMedia? cover;
  final SharedAlbumsController controller;
  final int memberCount;
  final int mediaCount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: cover == null
                ? const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[Color(0xFF315C4C), Color(0xFF25253E)],
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.photo_library_rounded,
                        size: 58,
                        color: Colors.white24,
                      ),
                    ),
                  )
                : SharedMediaPreview(media: cover!, controller: controller),
          ),
        ),
        const SizedBox(height: 18),
        Text(album.title, style: Theme.of(context).textTheme.headlineMedium),
        if (album.description.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 7),
          Text(
            album.description,
            style: const TextStyle(color: Colors.white60, height: 1.42),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _InfoPill(icon: Icons.photo_outlined, label: '$mediaCount médias'),
            _InfoPill(
              icon: Icons.group_outlined,
              label: memberCount <= 1
                  ? 'Toi uniquement'
                  : '$memberCount membres',
            ),
            _InfoPill(
              icon: controller.canEdit(album.id)
                  ? Icons.add_a_photo_outlined
                  : Icons.visibility_outlined,
              label: controller.canEdit(album.id)
                  ? 'Ajout autorisé'
                  : 'Lecture seule',
            ),
          ],
        ),
      ],
    ),
  );
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .06),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white.withValues(alpha: .07)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 15, color: Colors.white54),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(color: Colors.white60, fontSize: 11.5),
        ),
      ],
    ),
  );
}

class _SharedHero extends StatelessWidget {
  const _SharedHero({required this.onCreate, required this.onJoin});

  final VoidCallback onCreate;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 21, 20, 18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFF294D41),
          Color(0xFF252641),
          Color(0xFF181A21),
        ],
      ),
      borderRadius: BorderRadius.circular(27),
      border: Border.all(color: const Color(0x335CE6B8)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Icon(Icons.people_alt_rounded, color: lumeAccent, size: 31),
        const SizedBox(height: 14),
        const Text(
          'Vos meilleurs moments, ensemble.',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w900,
            letterSpacing: -.7,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Chacun peut retrouver les photos et télécharger les originaux sans compression.',
          style: TextStyle(color: Colors.white60, height: 1.42),
        ),
        const SizedBox(height: 19),
        Row(
          children: <Widget>[
            Expanded(
              child: FilledButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Créer'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onJoin,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Rejoindre'),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SharedAlbumCard extends StatefulWidget {
  const _SharedAlbumCard({
    required this.album,
    required this.controller,
    required this.onTap,
  });

  final SharedAlbum album;
  final SharedAlbumsController controller;
  final VoidCallback onTap;

  @override
  State<_SharedAlbumCard> createState() => _SharedAlbumCardState();
}

class _SharedAlbumCardState extends State<_SharedAlbumCard> {
  @override
  void initState() {
    super.initState();
    if (widget.controller.mediaFor(widget.album.id).isEmpty) {
      unawaited(widget.controller.loadAlbum(widget.album.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.controller.mediaFor(widget.album.id);
    final cover = media.cast<SharedMedia?>().firstWhere(
      (item) => item?.id == widget.album.coverMediaId,
      orElse: () => media.firstOrNull,
    );
    final role = widget.controller.roleFor(widget.album.id);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(23),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Ink(
          height: 158,
          decoration: BoxDecoration(
            color: const Color(0xFF171920),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: Colors.white.withValues(alpha: .07)),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 142,
                height: double.infinity,
                child: cover == null
                    ? const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: <Color>[
                              Color(0xFF315A4D),
                              Color(0xFF292840),
                            ],
                          ),
                        ),
                        child: Icon(
                          Icons.photo_library_rounded,
                          color: Colors.white24,
                          size: 42,
                        ),
                      )
                    : SharedMediaPreview(
                        media: cover,
                        controller: widget.controller,
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 13, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        widget.album.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        media.isEmpty
                            ? 'Aucun média'
                            : media.length == 1
                            ? '1 média'
                            : '${media.length} médias',
                        style: const TextStyle(
                          color: Color(0x75FFFFFF),
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Icon(
                            role == SharedAlbumRole.viewer
                                ? Icons.visibility_outlined
                                : Icons.cloud_done_outlined,
                            size: 16,
                            color: lumeAccent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              role == SharedAlbumRole.owner
                                  ? 'Ton album'
                                  : role == SharedAlbumRole.editor
                                  ? 'Tu peux contribuer'
                                  : 'Consultation',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: lumeAccent,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PendingInviteCard extends StatelessWidget {
  const _PendingInviteCard({
    required this.joining,
    required this.onJoin,
    required this.onDismiss,
  });

  final bool joining;
  final VoidCallback onJoin;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Container(
      padding: const EdgeInsets.fromLTRB(15, 12, 8, 12),
      decoration: BoxDecoration(
        color: lumeAccent.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: lumeAccent.withValues(alpha: .25)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.mark_email_unread_outlined, color: lumeAccent),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('Une invitation à rejoindre un album t’attend.'),
          ),
          TextButton(
            onPressed: joining ? null : onJoin,
            child: const Text('Accepter'),
          ),
          IconButton(
            tooltip: 'Ignorer',
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 19),
          ),
        ],
      ),
    ),
  );
}

class _UploadProgressCard extends StatelessWidget {
  const _UploadProgressCard({required this.controller});

  final SharedAlbumsController controller;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
    child: Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1C23),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: .07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.cloud_upload_outlined,
                color: lumeAccent,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  controller.uploadCurrentName ?? 'Préparation…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${controller.uploadCompleted}/${controller.uploadTotal}',
                style: const TextStyle(color: Color(0x75FFFFFF), fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: controller.uploadProgress,
            minHeight: 5,
            borderRadius: BorderRadius.circular(5),
            backgroundColor: Colors.white10,
            color: lumeAccent,
          ),
          const SizedBox(height: 8),
          const Text(
            'Envoi privé en qualité originale. Garde Lume ouverte pendant le transfert.',
            style: TextStyle(color: Colors.white38, fontSize: 11.5),
          ),
        ],
      ),
    ),
  );
}

class _EmptySharedAlbums extends StatelessWidget {
  const _EmptySharedAlbums({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(24, 32, 24, 30),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .035),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: Colors.white.withValues(alpha: .06)),
    ),
    child: Column(
      children: <Widget>[
        const Icon(Icons.group_work_outlined, size: 54, color: Colors.white24),
        const SizedBox(height: 15),
        const Text(
          'Aucun album partagé',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        const SizedBox(height: 7),
        const Text(
          'Crée un espace privé pour réunir les photos de tout le monde.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0x75FFFFFF), height: 1.4),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: onCreate,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Créer un album'),
        ),
      ],
    ),
  );
}

class _EmptySharedAlbum extends StatelessWidget {
  const _EmptySharedAlbum({required this.canAdd, required this.onAdd});

  final bool canAdd;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 20, 32, 70),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        const Icon(Icons.photo_album_outlined, color: Colors.white24, size: 65),
        const SizedBox(height: 18),
        Text(
          canAdd ? 'Ajoute le premier souvenir' : 'L’album est encore vide',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          canAdd
              ? 'Les photos seront copiées dans l’album sans modifier celles du téléphone.'
              : 'Un membre ajoutera bientôt des photos.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0x75FFFFFF), height: 1.45),
        ),
        if (canAdd) ...<Widget>[
          const SizedBox(height: 21),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Choisir des photos'),
          ),
        ],
      ],
    ),
  );
}

class _SharedServiceUnavailable extends StatelessWidget {
  const _SharedServiceUnavailable();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.cloud_off_rounded, size: 60, color: Colors.white24),
          SizedBox(height: 18),
          Text(
            'Le service cloud n’est pas configuré sur cette version.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ),
  );
}

class _SharedInlineError extends StatelessWidget {
  const _SharedInlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0x22FF7E8A),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0x44FF7E8A)),
    ),
    child: Column(
      children: <Widget>[
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 10),
        TextButton(onPressed: onRetry, child: const Text('Réessayer')),
      ],
    ),
  );
}

final class _AlbumDraft {
  const _AlbumDraft(this.title, this.description);

  final String title;
  final String description;
}

class _AlbumEditorDialog extends StatefulWidget {
  const _AlbumEditorDialog({this.album});

  final SharedAlbum? album;

  @override
  State<_AlbumEditorDialog> createState() => _AlbumEditorDialogState();
}

class _AlbumEditorDialogState extends State<_AlbumEditorDialog> {
  late final TextEditingController _title;
  late final TextEditingController _description;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.album?.title);
    _description = TextEditingController(text: widget.album?.description);
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: const Color(0xFF202229),
    title: Text(
      widget.album == null ? 'Nouvel album partagé' : 'Modifier l’album',
    ),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Titre'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _description,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Petite description (facultatif)',
            ),
          ),
        ],
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          final title = _title.text.trim();
          if (title.isEmpty) return;
          Navigator.of(
            context,
          ).pop(_AlbumDraft(title, _description.text.trim()));
        },
        child: Text(widget.album == null ? 'Créer' : 'Enregistrer'),
      ),
    ],
  );
}

Future<String?> _showJoinDialog(BuildContext context) async {
  final input = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        icon: const Icon(Icons.link_rounded, color: lumeAccent, size: 32),
        title: const Text('Rejoindre un album'),
        content: TextField(
          controller: input,
          autofocus: true,
          autocorrect: false,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Colle le lien ou le code reçu',
            border: OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(input.text),
            child: const Text('Rejoindre'),
          ),
        ],
      ),
    );
  } finally {
    input.dispose();
  }
}

Future<void> _showInviteSheet(
  BuildContext context,
  SharedAlbumsController controller,
  SharedAlbum album,
  SharedAlbumInvite invite,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1B1D24),
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.ios_share_rounded, color: lumeAccent, size: 38),
            const SizedBox(height: 14),
            const Text(
              'Invitation prête',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 7),
            Text(
              'Valable jusqu’au ${_shortDate(invite.expiresAt.toLocal())}.',
              style: const TextStyle(color: Color(0x75FFFFFF)),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(17),
              ),
              child: SelectableText(
                invite.token,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: invite.token),
                      );
                      if (sheetContext.mounted) {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                          const SnackBar(content: Text('Code copié.')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copier'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      await controller.shareInvite(album, invite);
                      if (sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                      }
                    },
                    icon: const Icon(Icons.share_rounded),
                    label: const Text('Envoyer'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _showMembersSheet(
  BuildContext context,
  SharedAlbumsController controller,
  SharedAlbum album,
) async {
  String? removingId;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1B1D24),
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) {
        final members = controller.membersFor(album.id);
        final currentUserId = controller.user?.id;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    members.length <= 1
                        ? '1 membre'
                        : '${members.length} membres',
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'Les membres peuvent toujours télécharger les originaux.',
                    style: TextStyle(color: Color(0x80FFFFFF)),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: members.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final member = members[index];
                        final isMe = member.userId == currentUserId;
                        final removable =
                            controller.owns(album.id) &&
                            member.role != SharedAlbumRole.owner &&
                            !isMe;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor:
                                member.role == SharedAlbumRole.owner
                                ? lumeAccent
                                : const Color(0xFF2B2E38),
                            foregroundColor:
                                member.role == SharedAlbumRole.owner
                                ? const Color(0xFF11150C)
                                : Colors.white,
                            child: Text(
                              member.displayName.trim().isEmpty
                                  ? 'L'
                                  : member.displayName.trim()[0].toUpperCase(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          title: Text(
                            isMe
                                ? '${member.displayName} (toi)'
                                : member.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(switch (member.role) {
                            SharedAlbumRole.owner => 'Propriétaire',
                            SharedAlbumRole.editor => 'Peut ajouter des photos',
                            SharedAlbumRole.viewer =>
                              'Consultation et téléchargement',
                          }),
                          trailing: removable
                              ? IconButton(
                                  tooltip: 'Retirer ce membre',
                                  onPressed: removingId == null
                                      ? () async {
                                          final confirmed = await showDialog<bool>(
                                            context: sheetContext,
                                            builder: (dialogContext) => AlertDialog(
                                              backgroundColor: const Color(
                                                0xFF202229,
                                              ),
                                              title: Text(
                                                'Retirer ${member.displayName} ?',
                                              ),
                                              content: const Text(
                                                'Cette personne n’aura plus accès à l’album. Les photos déjà enregistrées sur son téléphone resteront disponibles.',
                                              ),
                                              actions: <Widget>[
                                                TextButton(
                                                  onPressed: () => Navigator.of(
                                                    dialogContext,
                                                  ).pop(false),
                                                  child: const Text('Annuler'),
                                                ),
                                                FilledButton(
                                                  onPressed: () => Navigator.of(
                                                    dialogContext,
                                                  ).pop(true),
                                                  child: const Text('Retirer'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (confirmed != true ||
                                              !sheetContext.mounted) {
                                            return;
                                          }
                                          setSheetState(
                                            () => removingId = member.userId,
                                          );
                                          try {
                                            await controller.removeMember(
                                              album.id,
                                              member.userId,
                                            );
                                            if (sheetContext.mounted) {
                                              setSheetState(() {});
                                            }
                                          } catch (exception) {
                                            if (sheetContext.mounted) {
                                              ScaffoldMessenger.of(
                                                sheetContext,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    _errorText(exception),
                                                  ),
                                                ),
                                              );
                                            }
                                          } finally {
                                            if (sheetContext.mounted) {
                                              setSheetState(
                                                () => removingId = null,
                                              );
                                            }
                                          }
                                        }
                                      : null,
                                  icon: removingId == member.userId
                                      ? const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: lumeAccent,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.person_remove_outlined,
                                          color: Color(0xFFFF8793),
                                        ),
                                )
                              : null,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _showAccountSheet(
  BuildContext context,
  SharedAlbumsController controller,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1B1D24),
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircleAvatar(
              radius: 30,
              backgroundColor: lumeAccent,
              foregroundColor: const Color(0xFF11150C),
              child: Text(
                controller.displayName.trim().isEmpty
                    ? 'L'
                    : controller.displayName.trim()[0].toUpperCase(),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              controller.displayName,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 3),
            Text(
              controller.email ?? '',
              style: const TextStyle(color: Color(0x75FFFFFF)),
            ),
            const SizedBox(height: 18),
            ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Modifier mon nom'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await _editSharedDisplayName(context, controller);
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.logout_rounded,
                color: Color(0xFFFF8793),
              ),
              title: const Text('Se déconnecter'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await controller.signOut();
              },
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _editSharedDisplayName(
  BuildContext context,
  SharedAlbumsController controller,
) async {
  final input = TextEditingController(text: controller.displayName);
  try {
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: const Text('Ton nom dans les albums'),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: 48,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nom affiché',
            border: OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(input.text),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (value == null || value.trim().isEmpty || !context.mounted) return;
    await controller.updateDisplayName(value);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Nom mis à jour.')));
    }
  } catch (exception) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_errorText(exception))));
    }
  } finally {
    input.dispose();
  }
}

String _shortDate(DateTime date) {
  const months = <String>[
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String _errorText(Object exception) {
  if (exception is SharedAlbumRequestException) return exception.message;
  if (exception is SharedAlbumAuthenticationException) {
    return 'Reconnecte-toi pour continuer.';
  }
  if (exception is PlatformException) {
    return Platform.isIOS
        ? 'L’iPhone n’a pas pu terminer cette action.'
        : 'Android n’a pas pu terminer cette action.';
  }
  return 'Une erreur est survenue. Réessaie dans un instant.';
}
