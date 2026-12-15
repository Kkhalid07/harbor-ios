"""Offline libtorrent binding smoke test. No trackers, DHT, LSD or remote peers."""
from pathlib import Path
import tempfile, time, zipfile
import libtorrent as lt

def client():
    return lt.session(dict(listen_interfaces="127.0.0.1:0", outgoing_interfaces="127.0.0.1",
                           enable_dht=False, enable_lsd=False, enable_natpmp=False, enable_upnp=False,
                           close_redundant_connections=False, min_reconnect_time=2, allow_multiple_connections_per_ip=True, alert_mask=int(lt.alert.category_t.all_categories)))

def wait(check):
    until = time.monotonic() + 20
    while time.monotonic() < until:
        if check():
            return
        time.sleep(0.05)
    raise AssertionError("loopback test timed out")

def run(root, filename, magnet, mode):
    seed, fetch = client(), client()
    origin = root / "origin"
    origin.mkdir(exist_ok=True)
    with zipfile.ZipFile(".github/fixtures/harbor-playback.zip") as fixture:
        content = fixture.read(filename)
    (origin / filename).write_bytes(content)
    files = lt.file_storage()
    files.add_file(filename, len(content))
    meta = lt.create_torrent(files, 16384, mode)
    lt.set_piece_hashes(meta, str(origin))
    path = root / "local.torrent"
    path.write_bytes(lt.bencode(meta.generate()))
    info = lt.torrent_info(str(path))
    source = seed.add_torrent(dict(ti=info, save_path=str(origin)))
    wait(lambda: source.status().is_seeding)
    args = lt.parse_magnet_uri(lt.make_magnet_uri(source)) if magnet else lt.load_torrent_file(str(path))
    args.flags &= ~(lt.torrent_flags.auto_managed | lt.torrent_flags.paused)
    args.flags |= lt.torrent_flags.default_dont_download
    args.save_path = str(root / "fetch")
    h = fetch.add_torrent(args)
    h.connect_peer(("127.0.0.1", seed.listen_port()))
    wait(lambda: h.status().has_metadata)
    last = info.num_pieces() - 1
    for idx in (0, last, 1):
        h.piece_priority(idx, 7)
        h.set_piece_deadline(idx, 0)
        wait(lambda: h.have_piece(idx))
        assert not h.status().is_seeding
        h.read_piece(idx)
        result = []
        def collect():
            for event in fetch.pop_alerts():
                if isinstance(event, lt.read_piece_alert) and event.piece == idx:
                    result.append(bytes(event.buffer))
            return bool(result)
        wait(collect)
        assert result[0] == content[idx*16384:(idx+1)*16384]
    fetch.remove_torrent(h)
    wait(lambda: len(fetch.get_torrents()) == 0)
    seed.remove_torrent(source)
    print(filename, str(info.info_hashes().has_v1()), str(info.info_hashes().has_v2()), "magnet" if magnet else "file", "verified first, last, second pieces before completion")

if __name__ == "__main__":
    print("libtorrent binding", lt.version)
    for filename, use_magnet, mode in [("direct.mp4", True, lt.create_torrent.v1_only),
                                        ("signed.mkv", False, lt.create_torrent.v1_only),
                                        ("direct.mp4", True, lt.create_torrent.v2_only),
                                        ("signed.mkv", False, 0)]:
        with tempfile.TemporaryDirectory() as directory:
            run(Path(directory), filename, use_magnet, mode)
    with tempfile.TemporaryDirectory() as directory:
        offline = client()
        params = lt.parse_magnet_uri("magnet:?xt=urn:btih:" + "a" * 40)
        params.save_path = directory
        waiting = offline.add_torrent(params)
        time.sleep(0.3)
        assert not waiting.status().has_metadata and waiting.status().num_peers == 0
        offline.remove_torrent(waiting)
        wait(lambda: len(offline.get_torrents()) == 0)
        print("No peers: cancelled pending metadata and removed torrent")
