#!/usr/bin/env python3
"""Compile/run offline integration regressions without starting Verso, on a Mac: `mac/Verso/check.py`.
All clients use URLProtocol fixtures; credential access uses in-memory stubs. The endpoint calls go through the
client's session here, as no check installs the shared core (`CoreTransport`). A check of Swift that asks the core how
to arrange what it shows or what to keep (a page's view options, Verso's own notifications, the smart albums) links the core (VersoCore)
from what `mac/build-rust.sh` built.
"""
from pathlib import Path
import os
import subprocess
import concurrent.futures

repo = Path(__file__).resolve().parent
out = repo / 'build/integration-checks'
out.mkdir(parents=True, exist_ok=True)
api = sorted(str(p.relative_to(repo)) for p in (repo / 'Verso/API').glob('*.swift'))
models = [f'Verso/API/{s}.swift' for s in ['Models', 'Models+Albums', 'Models+Assets', 'Models+People']]
app = lambda s: f'Verso/App/{s}.swift'
support = lambda s: f'Verso/Support/{s}.swift'
cases = {
    'quick-look-downloads': ['Verso/Views/MacIntegration/MacQuickLook.swift', 'Tests/QuickLookDownloadChecks.swift'],
    'password-banner': api + ['Tests/PasswordBannerChecks.swift'],
    'null-strings': api + ['Tests/NullStringChecks.swift'],
    'server-errors': api + ['Tests/ServerErrorChecks.swift'],
    'apprise': api + ['Verso/Views/Account/ApprisePreferencesSection.swift', 'Tests/AppriseChecks.swift'],
    'metadata-state': models + ['Verso/API/Models+Metadata.swift', app('MetadataState'), 'Tests/verify-metadata-state.swift'],
    'admin-refresh': models + ['Verso/API/Models+Admin.swift', 'Verso/API/ImmichClient+Admin.swift', 'Verso/API/ServerTrust.swift', 'Verso/API/ServerAddress.swift', app('AdminModel'), 'Tests/check-admin-refresh.swift'],
    'paging-and-services': api + [app(s) for s in ['AppModel', 'AlbumPreviews', 'ExploreFolders', 'FolderCovers', 'PlaceVisits', 'AssetGridModel', 'PhotoHome', 'GridTileMetrics', 'GridArrangement', 'GridNewestEnd', 'CoreTimeline', 'AlbumsActions', 'LockedFolderMedia', 'LockedFolderTouchID', 'MetadataState', 'SharingModel', 'SmartAlbums', 'TaggedPhotos', 'UploadQueue', 'VersoNotifications']] + [support('ImagePipeline'), support('LiveMotions'), support('Formatters'), 'Verso/Core/CertificateQuestion.swift', 'Tests/VersoDriveStub.swift', 'Tests/check-search-paging.swift'],
    'sharing': api + [app('SharingModel'), 'Tests/SharingModelCheck.swift'],
    'upload': api + [app('UploadQueue'), app('VersoNotifications'), 'Tests/verify-upload.swift'],
    'map-annotation': api + [support('ImagePipeline'), 'Verso/Views/Albums/RemoteThumbnail.swift', 'Verso/Views/Explore/ExploreMapAnnotation.swift', 'Tests/MapAnnotationChecks.swift'],
    'explore': api + [support('ImagePipeline'), support('Formatters'), app('ExploreMapFit'), app('ExploreFolders'), 'Tests/ExploreChecks.swift'],
    'people-cache': api + [support('ImagePipeline'), 'Tests/people-network.swift'],
    'hdr-previews': api + [support('ImagePipeline'), support('HDRImage'), 'Tests/HDRPreviewChecks.swift'],
    'search': api + ['Tests/check-search.swift'],
    'smart-albums': api + [app('SmartAlbums'), 'Tests/SmartAlbumsChecks.swift'],
    'folder-covers': api + [app('SmartAlbums'), app('FolderCovers'), 'Tests/FolderCoversChecks.swift'],
    'oauth': api + ['Tests/OAuthChecks.swift'],
    'locked-folder-touch-id': api + [app('LockedFolderTouchID'), 'Tests/LockedFolderTouchIDChecks.swift'],
    'tag-picker': api + ['Verso/Views/Explore/ExploreTagPicker.swift', 'Tests/ExploreTagPickerChecks.swift'],
    'tagged-photos': api + [app('TaggedPhotos'), 'Tests/TaggedPhotosChecks.swift'],
    'toolbar-repair': [app('ToolbarRepair'), 'Tests/ToolbarRepairChecks.swift'],
    'update-channel': [app('UpdateChannel'), app('AppVersion'), 'Tests/UpdateChannelChecks.swift'],
    'grid-context-menu': ['Verso/Views/Grid/DeferredContextMenu.swift', 'Tests/GridContextMenuChecks.swift'],
    'viewer-scroll-pan': ['Verso/Views/Viewer/ViewerScrollPan.swift', 'Tests/ViewerScrollPanChecks.swift'],
    'viewer-swipe': ['Verso/Views/Viewer/ViewerSwipeNavigation.swift', 'Verso/Views/Viewer/ViewerScrollPan.swift', 'Tests/ViewerSwipeNavigationChecks.swift'],
    'viewer-motion': [app('ViewerMotionLayout'), 'Tests/ViewerMotionChecks.swift'],
    'card-layout': [app('CardLayout'), 'Tests/CardLayoutChecks.swift'],
    'inspector-editing': models + [app('AssetInspectorState'), 'Verso/Views/InlineEditableText.swift', 'Tests/InspectorEditingChecks.swift'],
    'search-layout': ['Verso/Views/Grid/GridHeaderLayout.swift', 'Tests/SearchLayoutChecks.swift'],
    'search-landing': api + [support('ImagePipeline'), 'Verso/Views/Albums/RemoteThumbnail.swift', 'Verso/Views/Search/SearchLandingView.swift', 'Tests/SearchLandingChecks.swift'],
    'import-status': ['Verso/Views/Upload/ImportStatusRow.swift', 'Tests/ImportStatusDesign.swift'],
    'notifications-panel': ['Verso/Views/Account/NotificationsPanel.swift', 'Tests/NotificationsPanelDesign.swift'],
    'app-icon-choice': [app('AppIconDesign'), 'Verso/Views/Settings/AppIconChoice.swift', 'Tests/AppIconChoiceDesign.swift'],
    'metadata': models + ['Verso/API/Models+Metadata.swift', 'Tests/verify-metadata.swift'],
    'transfer-cache': api + ['Tests/check-mac-transfer-cache.swift'],
    'original-drag': api + ['Verso/Views/Albums/AlbumAssetTransfer.swift', 'Verso/Views/Upload/UploadDropPolicy.swift', 'Verso/Views/MacIntegration/OriginalTransfer.swift', 'Verso/Views/MacIntegration/OriginalFilePromise.swift', support('JPEGConversion'), 'Tests/OriginalDragChecks.swift'],
    'photo-grid-layout': [app('GridTileMetrics'), app('GridZoomTransition'), app('MacGridZoom'), 'Verso/Views/Grid/PhotoGridGeometry.swift', 'Verso/Views/Grid/PhotoGridLayout.swift', 'Tests/PhotoGridLayoutChecks.swift'],
    'album-review': api + [app('AlbumsActions'), 'Verso/Views/Albums/AlbumAssetTransfer.swift', 'Tests/verify-album-review.swift'],
    'crosslink': [app('Crosslink'), 'Tests/CrosslinkChecks.swift'],
    'crosslink-navigation': [app('Crosslink'), app('CrosslinkNavigation'), 'Tests/CrosslinkNavigationChecks.swift'],
    'similar-photos': api + [app('SimilarPhotos'), app('SimilarPhotosAnalyzer'), app('SimilarPhotosModel'), app('AssetsStackMutation'), support('ImagePipeline'), support('Formatters'), 'Tests/SimilarPhotosChecks.swift'],
    'crosslink-page-navigation': [app('Crosslink'), app('CrosslinkNavigation'), 'Verso/Views/PageNavigation.swift', 'Verso/Views/PageNavigation+Crosslink.swift', 'Tests/CrosslinkPageNavigationChecks.swift'],
}

# The checks that link the shared core, and the core as the app links it: the bridge's bindings with Verso's wrapper and
# mac/Shared, in a module of their own (VersoCore), and the bridge's library.
with_core = {'paging-and-services', 'upload', 'explore', 'smart-albums', 'folder-covers'}
bridge = repo.parent / 'build'
core = out / 'core'
linking_core = ['-I', str(core), '-I', str(bridge / 'headers'), str(core / 'libVersoCore.a'),
                str(bridge / 'universal/libverso_bridge.a'), '-framework', 'Security', '-framework', 'SystemConfiguration']

def build_core():
    core.mkdir(parents=True, exist_ok=True)
    sources = [bridge / 'Generated/verso_bridge.swift', *sorted((repo / 'VersoCore').glob('*.swift')),
               *sorted((repo.parent / 'Shared').glob('*.swift'))]
    log = out / 'core.log'
    with log.open('w') as stream:
        # uniffi writes its bindings for Swift 5's checking, as the Xcode project builds them.
        built = subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', '-module-name', 'VersoCore', '-emit-library',
                                '-static', '-emit-module', '-emit-module-path', str(core / 'VersoCore.swiftmodule'),
                                '-I', str(bridge / 'headers'), *map(str, sources), '-o', str(core / 'libVersoCore.a')],
                               cwd=repo, stdout=stream, stderr=subprocess.STDOUT)
    if built.returncode:
        print(log.read_text())
        raise SystemExit('VersoCore did not build: build the bridge first (mac/build-rust.sh)')

def check(item):
    name, sources = item
    # tr(), compiled into each check as the app compiles it into its own module.
    sources = [*sources, '../Shared/Translation.swift']
    if name in with_core:
        sources = [*sources, *linking_core]
    if name == 'quick-look-downloads':
        # Open only access control for the offline harness; keep production download logic unchanged.
        exposed = out / 'MacQuickLook.swift'
        exposed.write_text((repo / sources[0]).read_text().replace('private ', ''))
        sources = [str(exposed), *sources[1:]]
    binary = out / name
    log = out / (name + '.log')
    with log.open('w') as stream:
        # Each step has its time: a check that waits for ever (on a runner without what it needs) fails, and names itself.
        try:
            build = subprocess.run(['swiftc', '-parse-as-library', *sources, '-o', str(binary)], cwd=repo, stdout=stream,
                                   stderr=subprocess.STDOUT, timeout=600)
            result = build.returncode or subprocess.run([str(binary)], cwd=repo, stdout=stream, stderr=subprocess.STDOUT,
                                                        timeout=120).returncode
        except subprocess.TimeoutExpired as expired:
            stream.write(f'\ntimed out after {expired.timeout} s: {expired.cmd[0]}\n')
            result = 1
    print(f'{"FAIL" if result else "PASS"} {name}', flush=True)
    return name, result, log

# Vision's feature prints need the Neural Engine or a GPU, which GitHub's virtual Macs lack: there that check waits for
# ever, so it runs on a real Mac alone.
if os.environ.get('GITHUB_ACTIONS') == 'true':
    cases.pop('similar-photos', None)
    print('SKIP similar-photos: no Neural Engine or GPU on this runner', flush=True)
if with_core & cases.keys():
    build_core()
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
    results = list(pool.map(check, cases.items()))
for name, result, log in results:
    print(f'{"FAIL" if result else "PASS"} {name}: {log.relative_to(repo)}')
    if result:
        print(log.read_text())
raise SystemExit(any(result for _, result, _ in results))
