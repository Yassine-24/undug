import { FormEvent, useEffect, useState } from "react";
import { Link, Navigate, Route, Routes, useNavigate, useParams } from "react-router-dom";
import { api, apiURL } from "./api";

type User = { id: string; email: string; username: string; role: string; banned: boolean; demo: boolean };
type ArtistProfile = {
  id: string;
  name: string;
  city: string;
  bio: string;
  genres: string[];
  backgroundURL?: string;
  weeklyListeners: number;
  verified: boolean;
  artworkURL: string | null;
  links: string;
};
type ReviewSubmission = {
  id: string;
  artistID: string;
  title: string;
  primaryGenre: string;
  secondaryGenre?: string;
  descriptors: string[];
  plannedReleaseDate?: string;
  releaseURL?: string;
  bio: string;
  explicit: boolean;
  unreleased: boolean;
  contributors: string;
  sampleDisclosure: string;
  rightsAttested: boolean;
  clipURL: string | null;
  artworkURL: string | null;
  coverURL?: string | null;
  artistProfile: ArtistProfile | null;
};

export function App() {
  return (
    <Routes>
      <Route path="/legal" element={<LegalPage />} />
      <Route path="/login" element={<LoginPage />} />
      <Route path="/*" element={<Protected />} />
    </Routes>
  );
}

function Protected() {
  const token = localStorage.getItem("undug.admin.token");
  const [role, setRole] = useState<string | null>(() => localStorage.getItem("undug.admin.role"));
  const [checkingRole, setCheckingRole] = useState(Boolean(token) && !localStorage.getItem("undug.admin.role"));

  useEffect(() => {
    if (!token || role) return;
    let active = true;
    api<{ user: { role: string } }>("/me")
      .then((result) => {
        if (!active) return;
        setRole(result.user.role);
        localStorage.setItem("undug.admin.role", result.user.role);
      })
      .catch(() => {
        if (!active) return;
        localStorage.removeItem("undug.admin.token");
        localStorage.removeItem("undug.admin.role");
        location.href = "/login";
      })
      .finally(() => { if (active) setCheckingRole(false); });
    return () => { active = false; };
  }, [role, token]);

  if (!token) return <Navigate to="/login" replace />;
  if (checkingRole || !role) return <p className="muted auth-check">Checking reviewer access…</p>;
  const isAdmin = role === "admin";
  if (!isAdmin && role !== "reviewer") return <Navigate to="/login" replace />;
  return (
    <div className="shell">
      <nav>
        <strong>undug admin</strong>
        <Link to="/moderation">Moderation</Link>
        <Link to="/reports">Reports</Link>
        {isAdmin && <>
          <Link to="/">Dashboard</Link>
          <Link to="/users">Users</Link>
          <Link to="/catalog">Artists and tracks</Link>
          <Link to="/legal">Legal</Link>
        </>}
        <button
          className="secondary"
          onClick={() => {
            localStorage.removeItem("undug.admin.token");
            localStorage.removeItem("undug.admin.role");
            location.href = "/login";
          }}
        >
          Log out
        </button>
      </nav>
      <main>
        <Routes>
          <Route path="/" element={isAdmin ? <DashboardPage /> : <Navigate to="/moderation" replace />} />
          <Route path="/moderation" element={<ModerationPage />} />
          <Route path="/reports" element={<ReportsPage />} />
          <Route path="/artists/:artistId" element={<ArtistReviewProfilePage />} />
          <Route path="/users" element={isAdmin ? <UsersPage /> : <Navigate to="/moderation" replace />} />
          <Route path="/catalog" element={isAdmin ? <CatalogPage /> : <Navigate to="/moderation" replace />} />
        </Routes>
      </main>
    </div>
  );
}

function LoginPage() {
  const navigate = useNavigate();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");

  async function onSubmit(event: FormEvent) {
    event.preventDefault();
    setError("");
    try {
      const result = await api<{ token: string; user: { role: string } }>("/auth/login", {
        method: "POST",
        body: JSON.stringify({ email, password }),
      });
      if (result.user.role !== "admin" && result.user.role !== "reviewer") throw new Error("Reviewer access only");
      localStorage.setItem("undug.admin.token", result.token);
      localStorage.setItem("undug.admin.role", result.user.role);
      navigate("/");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not sign in");
    }
  }

  return (
    <form className="login card" onSubmit={onSubmit}>
      <h1>undug admin</h1>
      <p className="muted">Sign in with an admin or reviewer account.</p>
      <p><input value={email} onChange={(e) => setEmail(e.target.value)} placeholder="Username or email" autoComplete="username" /></p>
      <p><input type="password" value={password} onChange={(e) => setPassword(e.target.value)} placeholder="Password" /></p>
      {error && <p>{error}</p>}
      <button type="submit">Log in</button>
    </form>
  );
}

function DashboardPage() {
  const [stats, setStats] = useState<Record<string, number> | null>(null);
  useEffect(() => {
    api<Record<string, number>>("/admin/dashboard").then(setStats).catch((err) => alert(err.message));
  }, []);
  if (!stats) return <p>Loading dashboard…</p>;
  return (
    <div>
      <h1>Dashboard</h1>
      <div className="stats">
        <div className="stat"><span>Signups</span><strong>{stats.signups}</strong></div>
        <div className="stat"><span>Daily active diggers</span><strong>{stats.dailyActiveDiggers}</strong></div>
        <div className="stat"><span>Digs</span><strong>{stats.digs}</strong></div>
        <div className="stat"><span>Follows</span><strong>{stats.follows}</strong></div>
        <div className="stat"><span>7-day revisits</span><strong>{stats.revisits7d}</strong></div>
      </div>
    </div>
  );
}

function ModerationPage() {
  const [items, setItems] = useState<ReviewSubmission[]>([]);
  const [reasons, setReasons] = useState<Record<string, string>>({});
  const [workingIDs, setWorkingIDs] = useState<string[]>([]);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  async function load(): Promise<boolean> {
    setLoading(true);
    setError("");
    try {
      const data = await api<{ submissions: ReviewSubmission[] }>("/admin/submissions");
      setItems(data.submissions);
      return true;
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not load review submissions.");
      return false;
    } finally {
      setLoading(false);
    }
  }
  async function decide(item: ReviewSubmission, decision: "approve" | "reject") {
    const reason = reasons[item.id]?.trim() ?? "";
    if (decision === "reject" && !reason) return;
    setWorkingIDs((current) => [...current, item.id]);
    setError("");
    try {
      const path = decision === "approve"
        ? `/admin/submissions/${encodeURIComponent(item.id)}/approve`
        : `/admin/submissions/${encodeURIComponent(item.id)}/reject`;
      await api(path, {
        method: "POST",
        body: JSON.stringify(decision === "approve" ? {} : { reason }),
      });
      setItems((current) => current.filter((row) => row.id !== item.id));
      setReasons((current) => { const next = { ...current }; delete next[item.id]; return next; });
    } catch (err) {
      setError(err instanceof Error ? err.message : `Could not ${decision} this submission.`);
    } finally {
      setWorkingIDs((current) => current.filter((id) => id !== item.id));
    }
  }
  useEffect(() => { void load(); }, []);
  return (
    <div>
      <div className="page-heading">
        <div>
          <h1>Moderation queue</h1>
          <p className="muted">Listen to the clip, review the artist profile, then make a decision.</p>
        </div>
        <button className="secondary" onClick={() => { void load(); }} disabled={loading}>
          {loading ? "Refreshing…" : "Refresh queue"}
        </button>
      </div>
      {error && <p className="notice error" role="alert">{error}</p>}
      {!loading && items.length === 0 && !error && <p className="muted">No pending submissions.</p>}
      {items.map((item) => (
        <article className="card review-card" key={item.id}>
          <div className="review-title-row">
            <div>
              <h2>{item.title}</h2>
              <p className="muted">{item.artistProfile?.name ?? item.artistID} · {item.primaryGenre}</p>
            </div>
            <Link className="profile-link" to={`/artists/${encodeURIComponent(item.artistID)}`}>
              Artist profile <span aria-hidden="true">↗</span>
            </Link>
          </div>

          <div className="review-media-grid">
            <ReviewCoverPreview source={item.artworkURL ?? item.coverURL ?? item.artistProfile?.artworkURL ?? null} title={item.title} />
            <div className="review-audio-wrap">
              <p className="review-label">Song preview</p>
              {item.clipURL ? <ReviewAudioPreview source={item.clipURL} onRefresh={load} /> : (
                <p className="notice error">The uploaded clip is missing its preview URL.</p>
              )}
            </div>
          </div>

          <p className="muted">{[item.artistProfile?.city, ...(item.artistProfile?.genres ?? [])].filter(Boolean).join(" · ")}</p>
          <p className="review-bio">{item.artistProfile?.bio || item.bio}</p>
          <div className="review-facts">
            {item.secondaryGenre && <span>{item.secondaryGenre}</span>}
            {item.descriptors?.map(tag => <span key={tag}>{tag}</span>)}
            {item.plannedReleaseDate && <span>{item.plannedReleaseDate.slice(0, 10)}</span>}
            <span>{item.unreleased ? "Unreleased" : "Released"}</span>
            {item.explicit && <span>Explicit</span>}
            <span>{item.rightsAttested ? "Rights attested" : "Rights missing"}</span>
            {item.contributors && <span>Contributors: {item.contributors}</span>}
            {item.sampleDisclosure && <span>Samples: {item.sampleDisclosure}</span>}
          </div>
          {item.releaseURL && safeExternalURL(item.releaseURL) && <a href={safeExternalURL(item.releaseURL)!} target="_blank" rel="noreferrer">Review release link ↗</a>}
          {item.artistProfile?.backgroundURL && <a href={item.artistProfile.backgroundURL} target="_blank" rel="noreferrer">Review artist background ↗</a>}
          {item.artistProfile?.links && safeExternalURL(item.artistProfile.links) && (
            <p className="review-external-link">
              <a href={safeExternalURL(item.artistProfile.links)!} target="_blank" rel="noreferrer">Open artist’s external profile ↗</a>
            </p>
          )}

          <div className="review-actions">
            <button onClick={() => { void decide(item, "approve"); }} disabled={workingIDs.includes(item.id)}>
              {workingIDs.includes(item.id) ? "Saving…" : "Approve"}
            </button>
            <input
              value={reasons[item.id] ?? ""}
              onChange={(event) => setReasons((current) => ({ ...current, [item.id]: event.target.value }))}
              placeholder="Reason required to reject"
              aria-label={`Reject reason for ${item.title}`}
              disabled={workingIDs.includes(item.id)}
            />
            <button
              className="secondary"
              onClick={() => { void decide(item, "reject"); }}
              disabled={workingIDs.includes(item.id) || !(reasons[item.id] ?? "").trim()}
            >
              Reject
            </button>
          </div>
        </article>
      ))}
    </div>
  );
}

function ReviewCoverPreview({ source, title }: { source: string | null; title: string }) {
  const [failed, setFailed] = useState(false);
  useEffect(() => { setFailed(false); }, [source]);
  if (!source || failed) {
    return <div className="review-cover review-cover-empty" aria-label="No cover art provided">No cover art</div>;
  }
  return <img className="review-cover" src={source} alt={`${title} cover art`} onError={() => setFailed(true)} />;
}

function ReviewAudioPreview({ source, onRefresh }: { source: string; onRefresh: () => Promise<boolean> }) {
  const [failed, setFailed] = useState(false);
  const [reload, setReload] = useState(0);
  useEffect(() => {
    setFailed(false);
    setReload(0);
  }, [source]);

  async function refreshPreview() {
    setFailed(false);
    try {
      const refreshed = await onRefresh();
      if (!refreshed) throw new Error("Preview refresh failed");
      setReload((current) => current + 1);
    } catch {
      setFailed(true);
    }
  }

  return (
    <div className="review-audio">
      <audio
        key={`${source}-${reload}`}
        controls
        preload="metadata"
        onCanPlay={() => setFailed(false)}
        onError={() => setFailed(true)}
      >
        <source src={source} type="audio/mp4" />
        Your browser does not support audio playback.
      </audio>
      {failed && (
        <div className="review-audio-error" role="alert">
          <span>Preview didn’t load. Refresh its secure media link and try again.</span>
          <button className="secondary" onClick={() => { void refreshPreview(); }}>Refresh preview</button>
        </div>
      )}
    </div>
  );
}

function ArtistReviewProfilePage() {
  const { artistId = "" } = useParams();
  const [artist, setArtist] = useState<ArtistProfile | null>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  useEffect(() => {
    let active = true;
    setLoading(true);
    setArtist(null);
    setError("");
    api<{ artist: ArtistProfile }>(`/admin/artists/${encodeURIComponent(artistId)}`)
      .then((result) => { if (active) setArtist(result.artist); })
      .catch((err) => { if (active) setError(err instanceof Error ? err.message : "Artist profile could not be loaded."); })
      .finally(() => { if (active) setLoading(false); });
    return () => { active = false; };
  }, [artistId]);

  if (loading) return <p className="muted">Loading artist profile…</p>;
  if (!artist) return <div><p className="notice error" role="alert">{error || "Artist profile not found."}</p><Link to="/moderation">Back to moderation</Link></div>;
  const externalURL = safeExternalURL(artist.links);
  return (
    <div>
      <p><Link to="/moderation">← Back to moderation</Link></p>
      <article className="card artist-review-profile">
        {artist.artworkURL && <img src={artist.artworkURL} alt={`${artist.name} profile`} />}
        <div>
          <p className="muted">Artist profile · {artist.id}</p>
          <h1>{artist.name}{artist.verified ? " ✓" : ""}</h1>
          <p className="muted">{[artist.city, ...artist.genres].filter(Boolean).join(" · ")}</p>
          <p>{artist.bio || "This artist has not added a bio yet."}</p>
          <p className="muted">{artist.weeklyListeners} weekly listeners</p>
          {externalURL ? <a href={externalURL} target="_blank" rel="noreferrer">Open artist’s external profile ↗</a> : (
            <p className="muted">No external artist link provided.</p>
          )}
        </div>
      </article>
    </div>
  );
}

function safeExternalURL(raw: string): string | null {
  const value = raw.trim();
  if (!value) return null;
  const normalized = value.includes("://") ? value : `https://${value}`;
  try {
    const url = new URL(normalized);
    return ["http:", "https:"].includes(url.protocol) && url.hostname ? url.href : null;
  } catch {
    return null;
  }
}

function ReportsPage() {
  const [items, setItems] = useState<any[]>([]);
  async function load() {
    const data = await api<{ reports: any[] }>("/admin/reports");
    setItems(data.reports);
  }
  useEffect(() => { load().catch((err) => alert(err.message)); }, []);
  return (
    <div>
      <h1>Reports</h1>
      {items.map((item) => (
        <div className="card" key={item.id}>
          <p>{item.kind} · {item.target_id}</p>
          <p className="muted">{item.details}</p>
          <div className="row">
            {!item.resolved && <button onClick={async () => { await api(`/admin/reports/${item.id}/resolve`, { method: "POST", body: "{}" }); await load(); }}>Resolve</button>}
            <button className="secondary" onClick={async () => { await api(`/admin/tracks/${item.target_id}/takedown`, { method: "POST", body: "{}" }); await api(`/admin/reports/${item.id}/resolve`, { method: "POST", body: "{}" }); await load(); }}>Takedown</button>
          </div>
        </div>
      ))}
    </div>
  );
}

function UsersPage() {
  const [q, setQ] = useState("");
  const [users, setUsers] = useState<User[]>([]);
  const [invite, setInvite] = useState("");
  const [deletingID, setDeletingID] = useState<string | null>(null);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  async function load(query = q) {
    const data = await api<{ users: User[] }>(`/admin/users?q=${encodeURIComponent(query)}`);
    setUsers(data.users);
  }
  async function deleteUser(user: User) {
    const confirmed = window.confirm(
      `Permanently delete @${user.username}? This removes the account, saved activity, and artist uploads.`,
    );
    if (!confirmed) return;
    setDeletingID(user.id);
    setError("");
    setNotice("");
    try {
      await api(`/admin/users/${user.id}`, { method: "DELETE" });
      setUsers((current) => current.filter((row) => row.id !== user.id));
      setNotice(`Deleted @${user.username}.`);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not delete that account.");
    } finally {
      setDeletingID(null);
    }
  }
  useEffect(() => { load("").catch((err) => alert(err.message)); }, []);
  return (
    <div>
      <h1>Users</h1>
      {error && <p className="notice error" role="alert">{error}</p>}
      {notice && <p className="notice success" role="status">{notice}</p>}
      <div className="row">
        <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Search email or username" />
        <button onClick={() => load()}>Search</button>
        <button className="secondary" onClick={async () => {
          const data = await api<{ code: string }>("/admin/invites", { method: "POST", body: "{}" });
          setInvite(data.code);
        }}>Create artist invite</button>
        {invite && <span>Invite: {invite}</span>}
      </div>
      <table>
        <thead><tr><th>User</th><th>Role</th><th></th></tr></thead>
        <tbody>
          {users.map((user) => (
            <tr key={user.id}>
              <td>{user.username}<div className="muted">{user.email}{user.demo ? " · demo" : ""}</div></td>
              <td>{user.role}{user.banned ? " · banned" : ""}</td>
              <td className="row">
                <button className="secondary" onClick={async () => { await api(`/admin/users/${user.id}/ban`, { method: "POST", body: JSON.stringify({ banned: !user.banned }) }); await load(); }}>{user.banned ? "Unban" : "Ban"}</button>
                <button className="secondary" onClick={async () => { await api(`/admin/users/${user.id}/role`, { method: "POST", body: JSON.stringify({ role: "artist" }) }); await load(); }}>Grant artist</button>
                <button className="secondary" onClick={async () => { await api(`/admin/users/${user.id}/role`, { method: "POST", body: JSON.stringify({ role: "reviewer" }) }); await load(); }}>Grant reviewer</button>
                <button
                  className="danger"
                  disabled={deletingID === user.id}
                  aria-label={`Delete account @${user.username}`}
                  onClick={() => deleteUser(user)}
                >
                  {deletingID === user.id ? "Deleting…" : "Delete account"}
                </button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function CatalogPage() {
  const [artists, setArtists] = useState<any[]>([]);
  const [tracks, setTracks] = useState<any[]>([]);
  useEffect(() => {
    api<{ artists: any[] }>("/admin/artists").then((data) => setArtists(data.artists));
    api<{ tracks: any[] }>("/admin/tracks").then((data) => setTracks(data.tracks));
  }, []);
  return (
    <div>
      <h1>Artists and tracks</h1>
      <h2>Artists</h2>
      {artists.map((artist) => <p key={artist.id}>{artist.name} · {artist.city}{artist.demo ? " · demo" : ""}</p>)}
      <h2>Tracks</h2>
      {tracks.map((track) => <p key={track.id}>{track.title} · {track.status}{track.demo ? " · demo" : ""}</p>)}
    </div>
  );
}

function LegalPage() {
  const [privacy, setPrivacy] = useState("");
  const [terms, setTerms] = useState("");
  useEffect(() => {
    fetch(apiURL("/legal/privacy")).then((r) => r.text()).then(setPrivacy);
    fetch(apiURL("/legal/terms")).then((r) => r.text()).then(setTerms);
  }, []);
  return (
    <main>
      <h1>Legal drafts</h1>
      <p className="muted">DRAFT for lawyer review. Contact legal@undug.app</p>
      <pre>{privacy}</pre>
      <pre>{terms}</pre>
    </main>
  );
}
