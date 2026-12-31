import { useEffect, useState } from 'react';
import { collection, documentId, getCountFromServer, query, where } from 'firebase/firestore';
import { db } from '../lib/firebase';
import { useAuth } from './auth-provider';

export async function loadFollowCounts(uid: string) {
  const count = async (relation: string) => (await getCountFromServer(query(
    collection(db, 'profiles', uid, relation), where(documentId(), '!=', 'dump'),
  ))).data().count;
  const [followers, following] = await Promise.all([count('followers'), count('following')]);
  return { followers, following };
}

// Mounted only for visible rows / the open detail dialog. Aggregations do not
// download complete social graphs and never trust legacy profile counters.
export function UserFollowCounts({ uid }: { uid: string }) {
  const { user } = useAuth();
  const [result, setResult] = useState<{ key: string; followers: number; following: number } | null>(null);
  const [error, setError] = useState(false);
  const [retry, setRetry] = useState(0);
  const key = `${user?.uid}:${user?.role}:${uid}`;
  useEffect(() => {
    let active = true;
    setResult(null); setError(false);
    if (user?.role === 'admin') {
      loadFollowCounts(uid).then(value => { if (active) setResult({ ...value, key }); })
        .catch(() => { if (active) setError(true); });
    }
    return () => { active = false; };
  }, [key, retry, uid, user?.role]);
  if (user?.role !== 'admin') return null;
  return <div className="text-sm" data-follow-uid={uid}>
    {error ? <span role="alert">Không tải được số theo dõi.</span> : result?.key === key
      ? <span>{result.followers.toLocaleString()} fl · {result.following.toLocaleString()} đang theo dõi</span>
      : <span>Đang tải số theo dõi…</span>}
    <button className="block text-xs text-primary underline" onClick={() => setRetry(value => value + 1)}>Làm mới số theo dõi</button>
  </div>;
}
