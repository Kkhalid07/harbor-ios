#include "HarborP2P.h"
#include <libtorrent/session.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/torrent_status.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/alert_types.hpp>
#include <libtorrent/posix_disk_io.hpp>
#include <chrono>
#include <cstdint>
#include <memory>
#include <algorithm>
#include <cstring>
#include <set>
#include <vector>

namespace {
namespace lt = libtorrent;
using Piece = lt::piece_index_t;
using Clock = std::chrono::steady_clock;
struct Session {
    std::unique_ptr<lt::session> client;
    lt::torrent_handle handle;
    std::shared_ptr<lt::torrent_info const> info;
    int64_t offset = 0, size = 0, ready = 0, latency = -1;
    int pieceSize = 0, pending = -1, cached = -1, cacheSize = 0;
    int previous = -1, last = -1;
    Clock::time_point started;
    boost::shared_array<char> data;
    bool failed = false;
    std::set<int> wanted;

    void drain() {
        std::vector<lt::alert*> alerts;
        client->pop_alerts(&alerts);
        for (auto *a : alerts) {
            if (lt::alert_cast<lt::torrent_error_alert>(a) || lt::alert_cast<lt::file_error_alert>(a)
                || lt::alert_cast<lt::metadata_failed_alert>(a)) failed = true;
            auto *result = lt::alert_cast<lt::read_piece_alert>(a);
            if (!result || int(result->piece) != pending) continue;
            pending = -1;
            if (result->error || !result->buffer || result->size <= 0) { failed = true; continue; }
            cached = int(result->piece);
            data = result->buffer;
            cacheSize = result->size;
            latency = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - started).count();
        }
    }

    int64_t window(int64_t pos, int64_t length, bool prime) {
        if (pos < 0 || pos >= size || length <= 0) return -1;
        auto const begin = offset + pos;
        int first = int(begin / pieceSize);
        auto const end = begin + std::min(size - pos, length);
        int finish = std::min(first + 511, int((end - 1) / pieceSize));
        int tail = int((offset + size - 1) / pieceSize);
        if (previous != first || last != finish || (prime && !wanted.count(tail))) {
            std::set<int> next;
            for (int i = first; i <= finish; ++i) next.insert(i);
            if (prime) next.insert(tail); // indexes at the end of MP4 and Matroska
            std::vector<std::pair<Piece, lt::download_priority_t>> changes;
            for (int i : wanted) if (!next.count(i)) {
                handle.reset_piece_deadline(Piece(i));
                changes.emplace_back(Piece(i), lt::dont_download);
            }
            for (int i : next) if (!wanted.count(i)) changes.emplace_back(Piece(i), lt::top_priority);
            if (!changes.empty()) handle.prioritize_pieces(changes);
            for (int i = first; i <= std::min(first + 15, finish); ++i)
                if (!handle.have_piece(Piece(i))) handle.set_piece_deadline(Piece(i), (i-first)*250);
            if (prime && tail > finish && !handle.have_piece(Piece(tail)))
                handle.set_piece_deadline(Piece(tail), 500);
            wanted.swap(next);
            previous = first;
            last = finish;
        }
        int i = first;
        auto const snapshot = handle.status(lt::torrent_handle::query_pieces);
        if (snapshot.is_seeding) i = finish + 1;
        while (i <= finish && i < snapshot.pieces.size() && snapshot.pieces[Piece(i)]) ++i;
        ready = std::max<int64_t>(0, std::min(end, int64_t(i) * pieceSize) - begin);
        return ready;
    }
};
}

extern "C" void *hp_open(char const *source, char const *directory, char const *iface, HPConfig c) try {
    std::string uri(source);
    auto p = uri.rfind("magnet:", 0) == 0 ? lt::parse_magnet_uri(uri) : lt::load_torrent_file(uri);
    p.save_path = directory;
    p.flags &= ~(lt::torrent_flags::paused | lt::torrent_flags::auto_managed);
    p.flags |= lt::torrent_flags::default_dont_download;
    if (!c.pex) p.flags |= lt::torrent_flags::disable_pex;
    if (!c.lsd) p.flags |= lt::torrent_flags::disable_lsd;
    // Ignore explicit peer shortcuts from untrusted magnet URIs.
    p.peers.clear();
    p.file_priorities.clear();
    p.piece_priorities.clear();
    using S = lt::settings_pack;
    S cfg;
    cfg.set_str(S::user_agent, "HarborP2P/2.0.16");
    // Filling a sliding window can mark the torrent finished between reads.
    // Do not drop the peers needed for the next window or for seeking.
    cfg.set_bool(S::close_redundant_connections, false);
    cfg.set_int(S::min_reconnect_time, 2);
    cfg.set_bool(S::enable_dht, c.dht);
    cfg.set_bool(S::enable_lsd, c.lsd);
    cfg.set_bool(S::enable_upnp, false);
    cfg.set_bool(S::enable_natpmp, false);
    cfg.set_bool(S::ssrf_mitigation, true);
    cfg.set_bool(S::validate_https_trackers, true);
    cfg.set_bool(S::allow_idna, false);
    cfg.set_int(S::connections_limit, c.connections);
    cfg.set_int(S::download_rate_limit, c.downKiB * 1024);
    cfg.set_int(S::upload_rate_limit, c.upKiB * 1024);
    cfg.set_int(S::max_metadata_size, 8 * 1024 * 1024);
    cfg.set_int(S::alert_mask, int(lt::alert_category::error | lt::alert_category::storage));
    cfg.set_str(S::outgoing_interfaces, iface);
    cfg.set_str(S::listen_interfaces, std::string(iface) + ":0");
    lt::session_params params(cfg);
    params.disk_io_constructor = lt::posix_disk_io_constructor;
    auto state = std::make_unique<Session>();
    state->client = std::make_unique<lt::session>(std::move(params));
    state->handle = state->client->add_torrent(p);
    return state.release();
} catch (...) { return nullptr; }

extern "C" int32_t hp_status(void *context, HPStats *out) try {
    auto &s = *static_cast<Session*>(context);
    s.drain();
    auto st = s.handle.status(lt::status_flags_t{});
    if (s.failed || st.errc) return -1;
    if (!s.info && st.has_metadata) {
        s.info = s.handle.torrent_file();
        if (!s.info || s.info->num_files() > 10000 || s.info->piece_length() > 32 * 1024 * 1024) return -1;
        s.pieceSize = s.info->piece_length();
        for (auto index : s.info->files().file_range())
            if (s.info->files().file_flags(index) & lt::file_storage::flag_symlink) return -1;
    }
    *out = HPStats{st.num_peers, st.num_seeds, st.download_payload_rate, st.upload_payload_rate,
        s.client->is_dht_running() ? 1 : 0, s.info ? s.info->num_files() : 0, s.pieceSize,
        s.pending >= 0 ? 1 : 0, st.total_payload_download, st.total_payload_upload, s.ready, s.cacheSize, s.latency};
    return 0;
} catch (...) { return -1; }

extern "C" int64_t hp_file(void *context, int32_t index, char *name, int32_t capacity) try {
    auto &s = *static_cast<Session*>(context);
    if (!s.info || index < 0 || index >= s.info->num_files()) return -1;
    auto const &fs = s.info->files();
    lt::file_index_t i(index);
    auto path = fs.file_path(i);
    if (fs.pad_file_at(i) || int(path.size()) >= capacity) return -1;
    std::memcpy(name, path.c_str(), path.size()+1);
    return fs.file_size(i);
} catch (...) { return -1; }

extern "C" int32_t hp_select(void *context, int32_t index) try {
    auto &s = *static_cast<Session*>(context);
    if (!s.info || s.size || index < 0 || index >= s.info->num_files() || s.pieceSize <= 0) return -1;
    lt::file_index_t i(index);
    auto const offset = s.info->files().file_offset(i);
    auto const size = s.info->files().file_size(i);
    // Keep every piece index representable by the int-based window/read API.
    if (offset < 0 || size <= 0 || offset > INT64_MAX - size
        || (offset + size - 1) / s.pieceSize > INT32_MAX) return -1;
    s.offset = offset;
    s.size = size;
    return 0;
} catch (...) { return -1; }

extern "C" int64_t hp_window(void *context, int64_t position, int64_t length, int32_t prime) try {
    return static_cast<Session*>(context)->window(position, length, prime != 0);
} catch (...) { return -1; }

extern "C" int32_t hp_read(void *context, int64_t pos, uint8_t *out, int32_t capacity) try {
    auto &s = *static_cast<Session*>(context);
    if (pos < 0 || pos >= s.size || capacity < 1) return -1;
    int idx = int((s.offset + pos) / s.pieceSize);
    if (s.cached != idx) s.drain();
    if (s.failed) return -1;
    if (s.cached != idx) {
        if (s.pending == -1 && s.handle.have_piece(Piece(idx))) {
            s.pending = idx;
            s.started = Clock::now();
            s.handle.read_piece(Piece(idx));
        }
        return 0;
    }
    int delta = int((s.offset + pos) % s.pieceSize);
    auto count = std::min<int64_t>({s.size - pos, capacity, s.cacheSize - delta});
    if (count <= 0) return -1;
    std::memcpy(out, s.data.get() + delta, size_t(count));
    return int32_t(count);
} catch (...) { return -1; }

extern "C" void hp_limit(void *context, int32_t connections) try {
    static_cast<Session*>(context)->handle.set_max_connections(connections);
} catch (...) {}

extern "C" void hp_close(void *context) {
    std::unique_ptr<Session> s(static_cast<Session*>(context));
    try { if (s) s->client->pause(); } catch (...) {}
}
