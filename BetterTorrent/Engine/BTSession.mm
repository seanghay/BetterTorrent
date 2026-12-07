#import "BTSession.h"

#include <libtorrent/session.hpp>
#include <libtorrent/session_params.hpp>
#include <libtorrent/alert_types.hpp>
#include <libtorrent/torrent_handle.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/torrent_status.hpp>
#include <libtorrent/add_torrent_params.hpp>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/write_resume_data.hpp>
#include <libtorrent/create_torrent.hpp>
#include <libtorrent/announce_entry.hpp>
#include <libtorrent/peer_info.hpp>
#include <libtorrent/ip_filter.hpp>
#include <libtorrent/hex.hpp>
#include <libtorrent/bencode.hpp>

#include <fstream>
#include <sys/stat.h>
#include <mutex>
#include <unordered_map>
#include <unordered_set>

namespace lt = libtorrent;

static NSString *S(std::string const &s) { return [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding] ?: @""; }
static std::string C(NSString *s) { return s ? std::string(s.UTF8String) : std::string(); }

static std::vector<char> ReadFile(std::string const &path) {
    std::ifstream f(path, std::ios::binary);
    return std::vector<char>((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
}

static void WriteFile(std::string const &path, std::vector<char> const &buf) {
    std::string tmp = path + ".tmp";
    { std::ofstream f(tmp, std::ios::binary | std::ios::trunc); f.write(buf.data(), (std::streamsize)buf.size()); }
    std::rename(tmp.c_str(), path.c_str());
}

static NSString *Host(std::string const &url) {
    if (url.empty()) return @"";
    return [NSURL URLWithString:S(url)].host ?: @"";
}

#pragma mark - Value objects

@interface BTTorrentStatus () { @public
    NSString *_ident, *_name, *_savePath, *_error, *_tracker;
    BTState _state; BOOL _paused, _autoManaged, _hasMetadata, _moving, _missing;
    double _progress, _availability; int64_t _total, _done, _downRate, _upRate, _downloaded, _uploaded, _added, _completed, _seedingTime;
    int _seeds, _peers, _seedsTotal, _peersTotal, _queue, _downLimit, _upLimit;
} @end
@implementation BTTorrentStatus @end

@interface BTEvent () { @public BTEventKind _kind; NSString *_ident, *_name, *_message; } @end
@implementation BTEvent @end

@interface BTUpdate () { @public NSArray<BTTorrentStatus *> *_changed; NSArray<NSString *> *_removed; NSArray<BTEvent *> *_events; int _dhtNodes, _port; } @end
@implementation BTUpdate @end

@interface BTFile () { @public int _index; NSString *_path; int64_t _size; double _progress; int _priority; } @end
@implementation BTFile @end

@interface BTPeer () { @public NSString *_address, *_client, *_flags; double _progress; int64_t _downRate, _upRate, _downloaded, _uploaded; } @end
@implementation BTPeer @end

@interface BTTracker () { @public NSString *_url, *_status; int _tier, _seeds, _peers, _downloaded, _nextAnnounce; } @end
@implementation BTTracker @end

@interface BTInfo () { @public NSString *_name, *_hashV1, *_hashV2, *_comment, *_creator; int64_t _created, _totalSize; int _pieceSize, _pieces; BOOL _isPrivate; NSArray<BTFile *> *_files; } @end
@implementation BTInfo @end

static BTEvent *Event(BTEventKind kind, NSString *ident, NSString *name, NSString *message) {
    BTEvent *e = [BTEvent new];
    e->_kind = kind; e->_ident = ident ?: @""; e->_name = name ?: @""; e->_message = message ?: @"";
    return e;
}

struct Meta { std::string comment, creator; std::time_t created = 0; };

// True when a file that should hold downloaded data is gone from disk.
template <typename Have, typename Prio>
static bool FilesMissing(lt::file_storage const &fs, std::string const &save, Have have, Prio prio) {
    for (auto idx : fs.file_range()) {
        if (fs.pad_file_at(idx) || fs.file_size(idx) == 0 || prio(idx) == lt::dont_download) continue;
        auto first = fs.map_file(idx, 0, 0).piece, last = fs.map_file(idx, fs.file_size(idx) - 1, 0).piece;
        bool data = false;
        for (auto p = first; p <= last && !data; ++p) data = have(p);
        struct stat sb;
        if (data && stat(fs.file_path(idx, save).c_str(), &sb) != 0) return true;
    }
    return false;
}

static BTInfo *MakeInfo(lt::torrent_info const &ti, Meta const &m, bool withFiles) {
    BTInfo *i = [BTInfo new];
    i->_name = S(ti.name());
    i->_hashV1 = ti.info_hashes().has_v1() ? S(lt::aux::to_hex(ti.info_hashes().v1)) : @"";
    i->_hashV2 = ti.info_hashes().has_v2() ? S(lt::aux::to_hex(ti.info_hashes().v2)) : @"";
    i->_comment = S(m.comment);
    i->_creator = S(m.creator);
    i->_created = (int64_t)m.created;
    i->_totalSize = ti.total_size();
    i->_pieceSize = ti.piece_length();
    i->_pieces = ti.num_pieces();
    i->_isPrivate = ti.priv();
    NSMutableArray *files = [NSMutableArray array];
    if (withFiles) {
        auto const &fs = ti.layout();
        for (auto idx : fs.file_range()) {
            if (fs.pad_file_at(idx)) continue;
            BTFile *f = [BTFile new];
            f->_index = static_cast<int>(idx);
            f->_path = S(fs.file_path(idx));
            f->_size = fs.file_size(idx);
            f->_priority = 4;
            [files addObject:f];
        }
    }
    i->_files = files;
    return i;
}

static void ApplyPack(lt::settings_pack &p, NSDictionary *s) {
    auto num = [&](NSString *k, int def) { NSNumber *n = s[k]; return n ? n.intValue : def; };
    auto str = [&](NSString *k) { NSString *v = s[k]; return C(v ?: @""); };
    p.set_int(lt::settings_pack::download_rate_limit, num(@"downLimit", 0) * 1024);
    p.set_int(lt::settings_pack::upload_rate_limit, num(@"upLimit", 0) * 1024);
    p.set_int(lt::settings_pack::active_downloads, num(@"activeDownloads", 3));
    p.set_int(lt::settings_pack::active_seeds, num(@"activeSeeds", 5));
    p.set_int(lt::settings_pack::active_limit, std::max(num(@"activeDownloads", 3) + num(@"activeSeeds", 5), 15));
    p.set_int(lt::settings_pack::connections_limit, num(@"maxConnections", 500));
    p.set_bool(lt::settings_pack::enable_upnp, num(@"upnp", 1));
    p.set_bool(lt::settings_pack::enable_natpmp, num(@"upnp", 1));
    p.set_bool(lt::settings_pack::enable_dht, num(@"dht", 1));
    p.set_bool(lt::settings_pack::enable_lsd, num(@"lsd", 1));

    int port = num(@"port", 0);
    std::string iface = str(@"interface");
    std::string host = iface.empty() ? "0.0.0.0" : iface;
    std::string ps = std::to_string(port);
    p.set_str(lt::settings_pack::listen_interfaces, iface.empty() ? "0.0.0.0:" + ps + ",[::]:" + ps : host + ":" + ps);
    p.set_str(lt::settings_pack::outgoing_interfaces, iface);

    int enc = num(@"encryption", 0);
    int policy = enc == 1 ? lt::settings_pack::pe_forced : enc == 2 ? lt::settings_pack::pe_disabled : lt::settings_pack::pe_enabled;
    p.set_int(lt::settings_pack::out_enc_policy, policy);
    p.set_int(lt::settings_pack::in_enc_policy, policy);
    p.set_int(lt::settings_pack::allowed_enc_level, lt::settings_pack::pe_both);

    int proxy = num(@"proxyType", 0);
    bool auth = !str(@"proxyUser").empty();
    int type = proxy == 1 ? (auth ? lt::settings_pack::socks5_pw : lt::settings_pack::socks5)
             : proxy == 2 ? (auth ? lt::settings_pack::http_pw : lt::settings_pack::http)
             : lt::settings_pack::none;
    p.set_int(lt::settings_pack::proxy_type, type);
    p.set_str(lt::settings_pack::proxy_hostname, str(@"proxyHost"));
    p.set_int(lt::settings_pack::proxy_port, num(@"proxyPort", 1080));
    p.set_str(lt::settings_pack::proxy_username, str(@"proxyUser"));
    p.set_str(lt::settings_pack::proxy_password, str(@"proxyPass"));
    p.set_bool(lt::settings_pack::proxy_hostnames, true);
    p.set_bool(lt::settings_pack::proxy_peer_connections, true);
    p.set_bool(lt::settings_pack::proxy_tracker_connections, true);
}

#pragma mark - Session

@implementation BTSession {
    std::unique_ptr<lt::session> _session;
    std::string _dir;
    std::mutex _lock;
    std::unordered_map<std::string, lt::torrent_handle> _handles;
    std::unordered_map<std::string, BTState> _lastState;
    std::unordered_map<std::string, NSString *> _hosts;
    std::unordered_map<std::string, Meta> _meta;
    std::unordered_set<std::string> _removed;
    std::unordered_set<std::string> _missing;
    std::vector<std::pair<std::string, std::string>> _newMissing;
    int _dhtNodes, _port, _tick, _pendingSaves;
    bool _pex;
}

- (instancetype)initWithStateDirectory:(NSString *)dir settings:(NSDictionary *)settings {
    self = [super init];
    _dir = C(dir);
    _pex = [settings[@"pex"] ?: @YES boolValue];
    [NSFileManager.defaultManager createDirectoryAtPath:[dir stringByAppendingPathComponent:@"resume"] withIntermediateDirectories:YES attributes:nil error:nil];

    lt::session_params params;
    auto state = ReadFile(_dir + "/session.state");
    if (!state.empty()) {
        lt::error_code ec;
        lt::bdecode_node n = lt::bdecode(state, ec);
        if (!ec) params = lt::read_session_params(n, lt::session_handle::save_dht_state);
    }
    auto &p = params.settings;
    p.set_int(lt::settings_pack::alert_mask, lt::alert_category::status | lt::alert_category::error | lt::alert_category::storage | lt::alert_category::port_mapping);
    p.set_str(lt::settings_pack::user_agent, "BetterTorrent/1.0 libtorrent/" LIBTORRENT_VERSION);
    p.set_int(lt::settings_pack::alert_queue_size, 10000);
    ApplyPack(p, settings);
    _session = std::make_unique<lt::session>(std::move(params));

    NSString *resumeDir = [dir stringByAppendingPathComponent:@"resume"];
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:resumeDir error:nil]) {
        if (![file.pathExtension isEqualToString:@"resume"]) continue;
        auto buf = ReadFile(C([resumeDir stringByAppendingPathComponent:file]));
        lt::error_code ec;
        lt::add_torrent_params atp = lt::read_resume_data(buf, ec);
        if (ec) continue;
        if (!_pex) atp.flags |= lt::torrent_flags::disable_pex;
        std::string id = lt::aux::to_hex(atp.ti ? atp.ti->info_hashes().get_best() : atp.info_hashes.get_best());
        if (atp.ti && FilesMissing(atp.ti->layout(), atp.save_path,
                [&](lt::piece_index_t p) { return atp.have_pieces.size() > static_cast<int>(p) && atp.have_pieces.get_bit(p); },
                [&](lt::file_index_t f) { return static_cast<int>(f) < int(atp.file_priorities.size()) ? atp.file_priorities[static_cast<std::size_t>(static_cast<int>(f))] : lt::default_priority; })) {
            // Keep the saved progress and stay paused, instead of quietly downloading everything again.
            atp.flags |= lt::torrent_flags::paused | lt::torrent_flags::no_verify_files;
            atp.flags &= ~lt::torrent_flags::auto_managed;
            _missing.insert(id);
            _newMissing.emplace_back(id, atp.ti->name());
        }
        _meta[id] = Meta{atp.comment, atp.created_by, atp.creation_date};
        _session->async_add_torrent(std::move(atp));
    }
    return self;
}

- (void)applySettings:(NSDictionary *)settings {
    lt::settings_pack p;
    ApplyPack(p, settings);
    _session->apply_settings(std::move(p));
    BOOL pex = [settings[@"pex"] ?: @YES boolValue];
    if (pex != _pex) [self setPex:pex];
}

- (void)setPex:(BOOL)enabled {
    std::lock_guard<std::mutex> g(_lock);
    _pex = enabled;
    for (auto &[k, h] : _handles) {
        if (enabled) h.unset_flags(lt::torrent_flags::disable_pex);
        else h.set_flags(lt::torrent_flags::disable_pex);
    }
}

- (NSInteger)loadIPFilter:(NSString *)path {
    lt::ip_filter filter;
    NSInteger count = 0;
    if (path.length) {
        std::ifstream f(C(path));
        std::string line;
        while (std::getline(f, line)) {
            if (line.empty() || line[0] == '#') continue;
            std::string range = line;
            auto comma = range.find(',');
            if (comma != std::string::npos) range = range.substr(0, comma);
            else { auto colon = range.rfind(':'); if (colon != std::string::npos) range = range.substr(colon + 1); }
            auto dash = range.find('-');
            if (dash == std::string::npos) continue;
            auto trim = [](std::string s) {
                s.erase(0, s.find_first_not_of(" \t\r"));
                s.erase(s.find_last_not_of(" \t\r") + 1);
                std::string out; bool lead = true;
                for (size_t i = 0; i < s.size(); i++) {
                    if (s[i] == '0' && lead && i + 1 < s.size() && s[i + 1] != '.') continue;
                    out += s[i]; lead = s[i] == '.';
                }
                return out;
            };
            lt::error_code e1, e2;
            auto a = lt::make_address_v4(trim(range.substr(0, dash)), e1);
            auto b = lt::make_address_v4(trim(range.substr(dash + 1)), e2);
            if (e1 || e2) continue;
            filter.add_rule(a, b, lt::ip_filter::blocked);
            count++;
        }
    }
    _session->set_ip_filter(filter);
    return count;
}

- (lt::torrent_handle)handle:(NSString *)ident {
    std::lock_guard<std::mutex> g(_lock);
    auto it = _handles.find(C(ident));
    return it == _handles.end() ? lt::torrent_handle() : it->second;
}

- (std::string)resumePath:(std::string const &)ident { return _dir + "/resume/" + ident + ".resume"; }

- (BTTorrentStatus *)convert:(lt::torrent_status const &)st ident:(std::string const &)ident {
    BTTorrentStatus *t = [BTTorrentStatus new];
    t->_ident = S(ident);
    t->_name = st.name.empty() ? t->_ident : S(st.name);
    t->_savePath = S(st.save_path);
    t->_error = st.errc ? S(st.errc.message()) : @"";
    NSString *host = Host(st.current_tracker);
    if (!host.length) { std::lock_guard<std::mutex> g(_lock); host = _hosts[ident] ?: @""; }
    t->_tracker = host;
    t->_state = (BTState)st.state;
    t->_paused = bool(st.flags & lt::torrent_flags::paused);
    t->_autoManaged = bool(st.flags & lt::torrent_flags::auto_managed);
    t->_hasMetadata = st.has_metadata;
    t->_moving = st.moving_storage;
    { std::lock_guard<std::mutex> g(_lock); t->_missing = _missing.count(ident) > 0; }
    t->_progress = st.progress;
    t->_total = st.total_wanted;
    t->_done = st.total_wanted_done;
    t->_downRate = st.download_payload_rate;
    t->_upRate = st.upload_payload_rate;
    t->_downloaded = st.all_time_download;
    t->_uploaded = st.all_time_upload;
    t->_seeds = st.num_seeds;
    t->_peers = st.num_peers - st.num_seeds;
    t->_seedsTotal = std::max(st.num_complete, st.list_seeds);
    t->_peersTotal = std::max(st.num_incomplete, st.list_peers - st.list_seeds);
    t->_queue = static_cast<int>(st.queue_position);
    t->_downLimit = st.download_limit;
    t->_upLimit = st.upload_limit;
    t->_availability = st.distributed_copies;
    t->_added = st.added_time;
    t->_completed = st.completed_time;
    t->_seedingTime = st.seeding_duration.count();
    return t;
}

- (BTUpdate *)poll {
    _session->post_torrent_updates(lt::torrent_handle::query_name | lt::torrent_handle::query_save_path);
    _session->post_dht_stats();
    if (++_tick % 30 == 0) {
        std::lock_guard<std::mutex> g(_lock);
        for (auto &[k, h] : _handles)
            if (h.need_save_resume_data()) h.save_resume_data(lt::torrent_handle::save_info_dict | lt::torrent_handle::only_if_modified);
    }

    NSMutableDictionary<NSString *, BTTorrentStatus *> *changed = [NSMutableDictionary dictionary];
    NSMutableArray *removed = [NSMutableArray array], *events = [NSMutableArray array];

    std::vector<lt::alert *> alerts;
    _session->pop_alerts(&alerts);
    for (lt::alert *a : alerts) {
        if (auto *su = lt::alert_cast<lt::state_update_alert>(a)) {
            for (auto const &st : su->status) {
                std::string id = lt::aux::to_hex(st.info_hashes.get_best());
                { std::lock_guard<std::mutex> g(_lock); if (!_handles.count(id)) continue; }
                BTTorrentStatus *t = [self convert:st ident:id];
                changed[t->_ident] = t;
                auto last = _lastState.find(id);
                if (last != _lastState.end() && last->second == BTStateDownloading && (st.state == lt::torrent_status::finished || st.state == lt::torrent_status::seeding))
                    [events addObject:Event(BTEventFinished, t->_ident, t->_name, @"")];
                _lastState[id] = (BTState)st.state;
            }
        } else if (auto *ad = lt::alert_cast<lt::add_torrent_alert>(a)) {
            if (ad->error) {
                std::string name = ad->params.name;
                if (ad->params.ti) name = ad->params.ti->name();
                [events addObject:Event(BTEventAddFailed, @"", S(name), S(ad->error.message()))];
                continue;
            }
            std::string id = lt::aux::to_hex(ad->handle.info_hashes().get_best());
            std::string host;
            auto trackers = ad->handle.trackers();
            if (!trackers.empty()) host = trackers.front().url;
            {
                std::lock_guard<std::mutex> g(_lock);
                _handles[id] = ad->handle;
                _hosts[id] = Host(host);
                _removed.erase(id);
            }
            auto st = ad->handle.status(lt::torrent_handle::query_name | lt::torrent_handle::query_save_path);
            _lastState[id] = (BTState)st.state;
            changed[S(id)] = [self convert:st ident:id];
            if (!std::ifstream([self resumePath:id]).good())
                ad->handle.save_resume_data(lt::torrent_handle::save_info_dict);
        } else if (auto *rm = lt::alert_cast<lt::torrent_removed_alert>(a)) {
            std::string id = lt::aux::to_hex(rm->info_hashes.get_best());
            [removed addObject:S(id)];
            [changed removeObjectForKey:S(id)];
            _lastState.erase(id);
        } else if (auto *sr = lt::alert_cast<lt::save_resume_data_alert>(a)) {
            std::string id = lt::aux::to_hex(sr->handle.info_hashes().get_best());
            bool gone;
            { std::lock_guard<std::mutex> g(_lock); gone = _removed.count(id) || !_handles.count(id); }
            if (!gone) WriteFile([self resumePath:id], lt::write_resume_data_buf(sr->params));
            if (_pendingSaves > 0) _pendingSaves--;
        } else if (lt::alert_cast<lt::save_resume_data_failed_alert>(a)) {
            if (_pendingSaves > 0) _pendingSaves--;
        } else if (auto *md = lt::alert_cast<lt::metadata_received_alert>(a)) {
            md->handle.save_resume_data(lt::torrent_handle::save_info_dict);
        } else if (auto *te = lt::alert_cast<lt::torrent_error_alert>(a)) {
            std::string id = lt::aux::to_hex(te->handle.info_hashes().get_best());
            [events addObject:Event(BTEventError, S(id), S(te->handle.status(lt::torrent_handle::query_name).name), S(te->error.message()))];
        } else if (auto *fe = lt::alert_cast<lt::file_error_alert>(a)) {
            std::string id = lt::aux::to_hex(fe->handle.info_hashes().get_best());
            if (fe->error == boost::system::errc::no_such_file_or_directory) [self markMissing:fe->handle ident:id];
            else [events addObject:Event(BTEventError, S(id), S(fe->handle.status(lt::torrent_handle::query_name).name), S(fe->error.message()))];
        } else if (auto *mf = lt::alert_cast<lt::storage_moved_failed_alert>(a)) {
            std::string id = lt::aux::to_hex(mf->handle.info_hashes().get_best());
            [events addObject:Event(BTEventError, S(id), S(mf->handle.status(lt::torrent_handle::query_name).name), S(mf->error.message()))];
        } else if (auto *ds = lt::alert_cast<lt::dht_stats_alert>(a)) {
            int n = 0;
            for (auto const &b : ds->routing_table) n += b.num_nodes;
            _dhtNodes = n;
        } else if (auto *ls = lt::alert_cast<lt::listen_succeeded_alert>(a)) {
            if (ls->socket_type == lt::socket_type_t::tcp) _port = ls->port;
        }
    }

    {
        std::lock_guard<std::mutex> g(_lock);
        for (auto &[id, name] : _newMissing) [events addObject:Event(BTEventMissing, S(id), S(name), @"")];
        _newMissing.clear();
    }

    BTUpdate *u = [BTUpdate new];
    u->_changed = changed.allValues;
    u->_removed = removed;
    u->_events = events;
    u->_dhtNodes = _dhtNodes;
    u->_port = _port;
    return u;
}

- (void)shutdown {
    _session->pause();
    std::vector<lt::torrent_handle> handles;
    { std::lock_guard<std::mutex> g(_lock); for (auto &[k, h] : _handles) handles.push_back(h); }
    _pendingSaves = 0;
    for (auto &h : handles) {
        if (!h.is_valid() || !h.need_save_resume_data()) continue;
        h.save_resume_data(lt::torrent_handle::save_info_dict | lt::torrent_handle::flush_disk_cache);
        _pendingSaves++;
    }
    auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
    while (_pendingSaves > 0 && std::chrono::steady_clock::now() < deadline) {
        if (!_session->wait_for_alert(std::chrono::milliseconds(200))) continue;
        [self poll];
    }
    WriteFile(_dir + "/session.state", lt::write_session_params_buf(_session->session_state(lt::session_handle::save_dht_state), lt::session_handle::save_dht_state));
    new lt::session_proxy(_session->abort());
    _session.reset();
}

#pragma mark - Adding

+ (BTInfo *)infoForFile:(NSString *)path error:(NSString **)error {
    try {
        auto atp = lt::load_torrent_file(C(path));
        if (!atp.ti) { if (error) *error = @"The file is not a valid torrent."; return nil; }
        return MakeInfo(*atp.ti, Meta{atp.comment, atp.created_by, atp.creation_date}, true);
    } catch (std::exception const &e) {
        if (error) *error = S(e.what());
        return nil;
    }
}

+ (NSString *)nameForMagnet:(NSString *)uri {
    lt::error_code ec;
    auto atp = lt::parse_magnet_uri(C(uri), ec);
    if (ec) return nil;
    return atp.name.empty() ? S(lt::aux::to_hex(atp.info_hashes.get_best())) : S(atp.name);
}

- (NSString *)add:(lt::add_torrent_params &)atp savePath:(NSString *)savePath paused:(BOOL)paused {
    std::string id = lt::aux::to_hex(atp.ti ? atp.ti->info_hashes().get_best() : atp.info_hashes.get_best());
    { std::lock_guard<std::mutex> g(_lock); if (_handles.count(id)) return @"This torrent has already been added."; }
    atp.save_path = C(savePath);
    if (paused) { atp.flags |= lt::torrent_flags::paused; atp.flags &= ~lt::torrent_flags::auto_managed; }
    else { atp.flags &= ~lt::torrent_flags::paused; atp.flags |= lt::torrent_flags::auto_managed; }
    if (!_pex) atp.flags |= lt::torrent_flags::disable_pex;
    { std::lock_guard<std::mutex> g(_lock); _meta[id] = Meta{atp.comment, atp.created_by, atp.creation_date}; }
    _session->async_add_torrent(std::move(atp));
    return nil;
}

- (NSString *)addFile:(NSString *)path savePath:(NSString *)savePath priorities:(NSArray<NSNumber *> *)priorities paused:(BOOL)paused {
    lt::add_torrent_params atp;
    try { atp = lt::load_torrent_file(C(path)); }
    catch (std::exception const &e) { return S(e.what()); }
    if (priorities) {
        atp.file_priorities.resize(atp.ti->num_files(), lt::default_priority);
        for (NSUInteger i = 0; i < priorities.count && i < atp.file_priorities.size(); i++)
            atp.file_priorities[i] = lt::download_priority_t(static_cast<std::uint8_t>(priorities[i].intValue));
    }
    return [self add:atp savePath:savePath paused:paused];
}

- (NSString *)addMagnet:(NSString *)uri savePath:(NSString *)savePath paused:(BOOL)paused {
    lt::error_code ec;
    lt::add_torrent_params atp = lt::parse_magnet_uri(C(uri), ec);
    if (ec) return S(ec.message());
    return [self add:atp savePath:savePath paused:paused];
}

#pragma mark - Actions

- (void)pause:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    h.unset_flags(lt::torrent_flags::auto_managed);
    h.pause(lt::torrent_handle::graceful_pause);
}

- (void)resume:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    h.clear_error();
    bool missing;
    { std::lock_guard<std::mutex> g(_lock); missing = _missing.erase(C(ident)) > 0; }
    if (missing) h.force_recheck();
    h.set_flags(lt::torrent_flags::auto_managed);
    h.resume();
}

- (void)forceStart:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    h.clear_error();
    bool missing;
    { std::lock_guard<std::mutex> g(_lock); missing = _missing.erase(C(ident)) > 0; }
    if (missing) h.force_recheck();
    h.unset_flags(lt::torrent_flags::auto_managed);
    h.resume();
}

- (void)remove:(NSString *)ident deleteFiles:(BOOL)deleteFiles {
    lt::torrent_handle h;
    std::string id = C(ident);
    {
        std::lock_guard<std::mutex> g(_lock);
        auto it = _handles.find(id);
        if (it == _handles.end()) return;
        h = it->second;
        _handles.erase(it);
        _hosts.erase(id);
        _meta.erase(id);
        _removed.insert(id);
        _missing.erase(id);
    }
    std::remove([self resumePath:id].c_str());
    _session->remove_torrent(h, deleteFiles ? lt::session_handle::delete_files : lt::remove_flags_t{});
}

- (void)recheck:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    { std::lock_guard<std::mutex> g(_lock); _missing.erase(C(ident)); }
    h.force_recheck();
}

- (void)markMissing:(lt::torrent_handle const &)h ident:(std::string const &)id {
    {
        std::lock_guard<std::mutex> g(_lock);
        if (!_handles.count(id) || !_missing.insert(id).second) return;
        _newMissing.emplace_back(id, h.status(lt::torrent_handle::query_name).name);
    }
    h.unset_flags(lt::torrent_flags::auto_managed);
    h.pause();
    h.clear_error();
}

- (void)checkMissing {
    std::vector<std::pair<std::string, lt::torrent_handle>> handles;
    {
        std::lock_guard<std::mutex> g(_lock);
        for (auto &[id, h] : _handles) if (!_missing.count(id)) handles.emplace_back(id, h);
    }
    for (auto &[id, h] : handles) {
        if (!h.is_valid()) continue;
        auto ti = h.torrent_file();
        if (!ti) continue;
        auto st = h.status(lt::torrent_handle::query_pieces | lt::torrent_handle::query_save_path);
        if (st.moving_storage || st.state == lt::torrent_status::checking_files || st.state == lt::torrent_status::checking_resume_data) continue;
        bool all = st.pieces.empty() && st.is_seeding;
        auto prio = h.get_file_priorities();
        if (FilesMissing(ti->layout(), st.save_path,
                [&](lt::piece_index_t p) { return all || (st.pieces.size() > static_cast<int>(p) && st.pieces.get_bit(p)); },
                [&](lt::file_index_t f) { return static_cast<int>(f) < int(prio.size()) ? prio[static_cast<std::size_t>(static_cast<int>(f))] : lt::default_priority; }))
            [self markMissing:h ident:id];
    }
}

- (void)locate:(NSString *)ident at:(NSString *)path {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    { std::lock_guard<std::mutex> g(_lock); _missing.erase(C(ident)); }
    h.clear_error();
    h.move_storage(C(path), lt::move_flags_t::reset_save_path);
    h.set_flags(lt::torrent_flags::auto_managed);
    h.resume();
}

- (void)reannounce:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    h.force_reannounce(0, -1, lt::torrent_handle::ignore_min_interval);
    h.force_dht_announce();
}

- (void)move:(NSString *)ident to:(NSString *)path { auto h = [self handle:ident]; if (h.is_valid()) h.move_storage(C(path)); }

- (void)queue:(NSString *)ident direction:(int)direction {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    switch (direction) {
        case -2: h.queue_position_top(); break;
        case -1: h.queue_position_up(); break;
        case 1: h.queue_position_down(); break;
        case 2: h.queue_position_bottom(); break;
    }
}

- (void)setFile:(NSString *)ident indexes:(NSArray<NSNumber *> *)indexes priority:(int)priority {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    auto prio = h.get_file_priorities();
    for (NSNumber *n in indexes)
        if (n.unsignedIntegerValue < prio.size()) prio[n.unsignedIntegerValue] = lt::download_priority_t(static_cast<std::uint8_t>(priority));
    h.prioritize_files(prio);
}

- (void)setLimits:(NSString *)ident down:(int)down up:(int)up {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    h.set_download_limit(down > 0 ? down * 1024 : -1);
    h.set_upload_limit(up > 0 ? up * 1024 : -1);
}

- (void)setTrackers:(NSString *)ident tiers:(NSArray<NSArray<NSString *> *> *)tiers {
    auto h = [self handle:ident];
    if (!h.is_valid()) return;
    std::vector<lt::announce_entry> list;
    int tier = 0;
    for (NSArray *urls in tiers) {
        for (NSString *url in urls) {
            lt::announce_entry e(C(url));
            e.tier = static_cast<std::uint8_t>(tier);
            list.push_back(e);
        }
        tier++;
    }
    h.replace_trackers(list);
    h.force_reannounce();
}

- (NSString *)magnet:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return nil;
    lt::add_torrent_params atp;
    atp.info_hashes = h.info_hashes();
    atp.name = h.status(lt::torrent_handle::query_name).name;
    for (auto const &ae : h.trackers()) { atp.trackers.push_back(ae.url); atp.tracker_tiers.push_back(ae.tier); }
    return S(lt::make_magnet_uri(atp));
}

#pragma mark - Details

- (BTInfo *)info:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return nil;
    auto ti = h.torrent_file();
    if (!ti) return nil;
    Meta m;
    { std::lock_guard<std::mutex> g(_lock); m = _meta[C(ident)]; }
    return MakeInfo(*ti, m, false);
}

- (NSArray<BTFile *> *)files:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return @[];
    auto ti = h.torrent_file();
    if (!ti) return @[];
    std::vector<std::int64_t> progress;
    h.file_progress(progress, lt::torrent_handle::piece_granularity);
    auto prio = h.get_file_priorities();
    lt::filenames fn(ti->layout(), h.get_renamed_files());
    NSMutableArray *out = [NSMutableArray array];
    for (auto idx : fn.file_range()) {
        if (fn.pad_file_at(idx)) continue;
        int i = static_cast<int>(idx);
        BTFile *f = [BTFile new];
        f->_index = i;
        f->_path = S(fn.file_path(idx));
        f->_size = fn.file_size(idx);
        f->_progress = f->_size > 0 && i < (int)progress.size() ? double(progress[i]) / double(f->_size) : 1;
        f->_priority = i < (int)prio.size() ? static_cast<int>(static_cast<std::uint8_t>(prio[i])) : 4;
        [out addObject:f];
    }
    return out;
}

- (NSArray<BTPeer *> *)peers:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return @[];
    std::vector<lt::peer_info> peers;
    h.get_peer_info(peers);
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:peers.size()];
    for (auto const &p : peers) {
        if (p.flags & lt::peer_info::i2p_socket) continue;
        BTPeer *o = [BTPeer new];
        auto ep = p.remote_endpoint();
        auto addr = ep.address();
        o->_address = addr.is_v6() ? [NSString stringWithFormat:@"[%@]:%d", S(addr.to_string()), ep.port()]
                                   : [NSString stringWithFormat:@"%@:%d", S(addr.to_string()), ep.port()];
        o->_client = S(p.client);
        std::string f;
        if (p.flags & lt::peer_info::interesting && !(p.flags & lt::peer_info::remote_choked)) f += 'D';
        if (p.flags & lt::peer_info::remote_interested && !(p.flags & lt::peer_info::choked)) f += 'U';
        if (p.flags & (lt::peer_info::rc4_encrypted | lt::peer_info::plaintext_encrypted)) f += 'E';
        if (p.flags & lt::peer_info::utp_socket) f += 'P';
        if (p.source & lt::peer_info::incoming) f += 'I';
        if (p.source & lt::peer_info::dht) f += 'H';
        if (p.source & lt::peer_info::pex) f += 'X';
        if (p.source & lt::peer_info::lsd) f += 'L';
        o->_flags = S(f);
        o->_progress = p.progress;
        o->_downRate = p.payload_down_speed;
        o->_upRate = p.payload_up_speed;
        o->_downloaded = p.total_download;
        o->_uploaded = p.total_upload;
        [out addObject:o];
    }
    return out;
}

- (NSArray<BTTracker *> *)trackers:(NSString *)ident {
    auto h = [self handle:ident];
    if (!h.is_valid()) return @[];
    auto now = lt::time_point_cast<lt::seconds32>(lt::clock_type::now());
    NSMutableArray *out = [NSMutableArray array];
    for (auto const &ae : h.trackers()) {
        BTTracker *t = [BTTracker new];
        t->_url = S(ae.url);
        t->_tier = ae.tier;
        t->_seeds = -1; t->_peers = -1; t->_downloaded = -1; t->_nextAnnounce = -1;
        NSString *status = @"Not contacted";
        bool working = false, updating = false;
        std::string message;
        for (auto const &ep : ae.endpoints) {
            for (auto const &ih : ep.info_hashes) {
                t->_seeds = std::max(t->_seeds, ih.scrape_complete);
                t->_peers = std::max(t->_peers, ih.scrape_incomplete);
                t->_downloaded = std::max(t->_downloaded, ih.scrape_downloaded);
                if (ih.updating) updating = true;
                if (ih.start_sent && ih.fails == 0) working = true;
                if (ih.fails > 0 && message.empty()) message = ih.message.empty() ? ih.last_error.message() : ih.message;
                if (ih.next_announce > now) {
                    int secs = int(lt::total_seconds(ih.next_announce - now));
                    if (t->_nextAnnounce < 0 || secs < t->_nextAnnounce) t->_nextAnnounce = secs;
                }
            }
        }
        if (updating) status = @"Updating…";
        else if (working) status = @"Working";
        else if (!message.empty()) status = S(message);
        t->_status = status;
        [out addObject:t];
    }
    return out;
}

#pragma mark - Create

+ (NSString *)createTorrent:(NSString *)source output:(NSString *)output trackers:(NSArray<NSArray<NSString *> *> *)trackers
                   webSeeds:(NSArray<NSString *> *)webSeeds pieceSize:(int)pieceSize isPrivate:(BOOL)isPrivate
                    comment:(NSString *)comment version:(int)version progress:(void (^)(double))progress magnet:(NSString **)magnet {
    try {
        lt::create_flags_t flags = version == 1 ? lt::create_torrent::v1_only : version == 2 ? lt::create_torrent::v2_only : lt::create_flags_t{};
        std::string src = C(source.stringByStandardizingPath);
        auto files = lt::list_files(src, [](std::string const &p) {
            auto name = p.substr(p.find_last_of('/') + 1);
            return name != ".DS_Store";
        }, flags);
        if (files.empty()) return @"There are no files to add.";
        lt::create_torrent ct(std::move(files), pieceSize, flags);
        int tier = 0;
        for (NSArray *urls in trackers) { for (NSString *u in urls) ct.add_tracker(C(u), tier); tier++; }
        for (NSString *u in webSeeds) ct.add_url_seed(C(u));
        ct.set_priv(isPrivate);
        if (comment.length) ct.set_comment(comment.UTF8String);
        ct.set_creator("BetterTorrent 1.0");
        int total = ct.num_pieces();
        lt::error_code ec;
        lt::set_piece_hashes(ct, C(source.stringByDeletingLastPathComponent), [&](lt::piece_index_t p) {
            if (progress) progress(double(static_cast<int>(p) + 1) / double(total));
        }, ec);
        if (ec) return S(ec.message());
        auto buf = ct.generate_buf();
        WriteFile(C(output), buf);
        auto atp = lt::load_torrent_buffer(buf);
        if (atp.ti) atp.name = atp.ti->name();
        *magnet = S(lt::make_magnet_uri(atp));
        return nil;
    } catch (std::exception const &e) {
        return S(e.what());
    }
}

@end
