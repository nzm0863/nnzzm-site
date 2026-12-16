import Link from "next/link";
import type { Metadata } from "next";

export const metadata: Metadata = {
  title: "Games",
  description:
    "ブラウザで遊べる自作ゲーム一覧。個人情報奪取作戦などのバカゲーを公開しています。",
  alternates: {
    canonical: "/games",
  },
  openGraph: {
    title: "Games | nnzzm.com",
    description: "ブラウザで遊べる自作ゲーム一覧。",
    url: "/games",
    images: ["/ogp-home.webp"],
  },
};

const games = [
  {
    title: "個人情報奪取作戦",
    description:
      "ファイアーウォールの壁を壊して、奥にある個人情報を奪うシューティング。スコア9999点を目指せ！（※全部フィクションです）キーボード操作のPC専用です。",
    href: "/games/info-defense.html",
    tags: ["シューティング", "バカゲー", "PC専用"],
  },
];

export default function GamesPage() {
  return (
    <main className="mx-auto max-w-7xl px-6 py-16">
      <section className="space-y-4">
        <h1 className="text-xl sm:text-5xl font-serif tracking-wide">Games</h1>
        <p className="max-w-3xl text-sm sm:text-lg leading-8 text-zinc-300">
          ブラウザでそのまま遊べる自作ゲームを置いています。
        </p>
      </section>

      <section className="mt-16 grid gap-8 md:grid-cols-2 xl:grid-cols-3">
        {games.map((game) => (
          <article
            key={game.title}
            className="group flex h-full flex-col overflow-hidden border border-zinc-800 bg-zinc-950/40 transition hover:border-sky-400"
          >
            <div className="space-y-4 p-5">
              <h2 className="text-xl font-serif leading-tight">{game.title}</h2>
              <p className="text-sm leading-7 text-zinc-400">{game.description}</p>
              <div className="flex flex-wrap gap-2">
                {game.tags.map((tag) => (
                  <span
                    key={tag}
                    className="rounded-full border border-pink-400/30 px-3 py-1 text-xs text-pink-300"
                  >
                    {tag}
                  </span>
                ))}
              </div>
              <div className="pt-2">
                <Link
                  href={game.href}
                  className="inline-block rounded-sm border border-zinc-700 px-4 py-3 transition hover:border-pink-400 hover:text-pink-400"
                >
                  遊ぶ
                </Link>
              </div>
            </div>
          </article>
        ))}
      </section>
    </main>
  );
}
