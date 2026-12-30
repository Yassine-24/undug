import { FormEvent, useEffect, useState } from "react";
import { Link, Navigate, Route, Routes, useNavigate } from "react-router-dom";
import { api, apiURL } from "./api";

type User = { id: string; email: string; username: string; role: string; banned: boolean; demo: boolean };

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
  if (!token) return <Navigate to="/login" replace />;
  return (
    <div className="shell">
      <nav>
        <strong>undug admin</strong>
        <Link to="/">Dashboard</Link>
        <Link to="/moderation">Moderation</Link>
        <Link to="/reports">Reports</Link>
        <Link to="/users">Users</Link>
        <Link to="/catalog">Artists and tracks</Link>
        <Link to="/legal">Legal</Link>
        <button
          className="secondary"
          onClick={() => {
            localStorage.removeItem("undug.admin.token");
            location.href = "/login";
          }}
        >
          Log out
        </button>
      </nav>
      <main>
        <Routes>
          <Route path="/" element={<DashboardPage />} />
          <Route path="/moderation" element={<ModerationPage />} />
          <Route path="/reports" element={<ReportsPage />} />
          <Route path="/users" element={<UsersPage />} />
          <Route path="/catalog" element={<CatalogPage />} />
        </Routes>
      </main>
    </div>
  );
}

function LoginPage() {
  const navigate = useNavigate();
  const [email, setEmail] = useState("admin@undug.app");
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
      if (result.user.role !== "admin") throw new Error("Admin access only");
      localStorage.setItem("undug.admin.token", result.token);
      navigate("/");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not sign in");
    }
  }

  return (
    <form className="login card" onSubmit={onSubmit}>
      <h1>undug admin</h1>
      <p className="muted">Admin accounts only. Role is checked on the server.</p>
      <p><input value={email} onChange={(e) => setEmail(e.target.value)} placeholder="Email" /></p>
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
  const [items, setItems] = useState<any[]>([]);
  const [reason, setReason] = useState("");
  async function load() {
    const data = await api<{ submissions: any[] }>("/admin/submissions");
    setItems(data.submissions);
  }
  useEffect(() => { load().catch((err) => alert(err.message)); }, []);
  return (
    <div>
      <h1>Moderation queue</h1>
      {items.length === 0 && <p className="muted">No pending submissions.</p>}
      {items.map((item) => (
        <div className="card" key={item.id}>
          <h2>{item.title}</h2>
          <p className="muted">{item.artistID} · {item.primaryGenre}</p>
          <p>{item.bio}</p>
          {item.clipURL && <audio controls src={item.clipURL} />}
          <div className="row">
            <button onClick={async () => { await api(`/admin/submissions/${item.id}/approve`, { method: "POST", body: "{}" }); await load(); }}>Approve</button>
            <input value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Reject reason" />
            <button className="secondary" onClick={async () => { await api(`/admin/submissions/${item.id}/reject`, { method: "POST", body: JSON.stringify({ reason }) }); setReason(""); await load(); }}>Reject</button>
          </div>
        </div>
      ))}
    </div>
  );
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
