import fs from "fs";
import path from "path";

const galleryRoot = path.join(process.cwd(), "public", "images", "gallery");
const outputFile = path.join(process.cwd(), "src", "content", "gallery.ts");
const GALLERY_BASE_URL = "https://img.nnzzm.com/gallery";

const titleMap: Record<string, string> = {
  lala: "ララ・サタリン・デビルーク",
  yami: "金色の闇",
  momo: "モモ・ベリア・デビルーク",
  mea: "黒咲芽亜",
  mikan: "結城美柑",
  haruna: "西蓮寺春菜",
  kotegawa: "古手川唯",
  momioka: "籾岡里紗",
  // original
  "game-charactor": "ゲームキャラクター(試作)",
  white: "白",
  black: "黒",
  pink: "ピンク",
};

const setTitleMap: Record<string, string> = {
  normal: "通常衣装",
  assortment: "詰め合わせ",
  miko: "巫女",
  shower: "シャワー",
  cheerleader: "チアリーダー",
  beach: "ビーチ",
  date: "デート",
  pajamas: "パジャマ",
  forest: "森",
  camisole: "キャミソール",
  cosplay: "いろんなコスプレ",
  whiteT: "白T",
  pink_camisole: "ピンクキャミソール",
  swimwear: "水着",
  sports:"スポーツ",

  r18_shower: "R18シャワー",
  r18_beach: "R18ビーチ",
  r18_towel: "R18タオル",
  r18_camisole: "R18キャミソール",
  r18_sports: "R18体操服",
  r18_nude: "R18ヌード",
};

const slugify = (category: string, character: string) =>
  `${category.toLowerCase()}-${character}`;

const categories = fs.readdirSync(galleryRoot).sort((a, b) => {
  if (a === "original") return 1;
  if (b === "original") return -1;

  return a.localeCompare(b);
});

const characterOrder = Object.keys(titleMap);
const galleries = categories.flatMap((category) => {
  const categoryPath = path.join(galleryRoot, category);

  if (!fs.statSync(categoryPath).isDirectory()) return [];

  const characters = fs.readdirSync(categoryPath).sort((a, b) => {
    const indexA = characterOrder.indexOf(a);
    const indexB = characterOrder.indexOf(b);

    if (indexA !== -1 && indexB !== -1) {
      return indexA - indexB;
    }

    if (indexA !== -1) return -1;
    if (indexB !== -1) return 1;

    return a.localeCompare(b);
  });

  return characters.map((character) => {
    const characterPath = path.join(categoryPath, character);

    const sets = fs
      .readdirSync(characterPath)
      .filter((set) => fs.statSync(path.join(characterPath, set)).isDirectory())
      // セットフォルダの更新日時が新しい順（最後に追加・更新したセットが先頭）
      .sort(
        (a, b) =>
          fs.statSync(path.join(characterPath, b)).mtimeMs -
          fs.statSync(path.join(characterPath, a)).mtimeMs,
      )
      .map((set) => {
        const setPath = path.join(characterPath, set);

        const images = fs
          .readdirSync(setPath)
          .filter((file) => file.endsWith(".webp") && file !== "cover.webp")
          .sort();

        // cover.webp の更新日時を ?v= に付ける（差し替え時にURLが変わり、キャッシュを回避できる）
        const coverPath = path.join(setPath, "cover.webp");
        const coverVersion = fs.existsSync(coverPath)
          ? Math.floor(fs.statSync(coverPath).mtimeMs / 1000)
          : 0;

        return {
          slug: set,
          title: setTitleMap[set] ?? set,
          cover: `${GALLERY_BASE_URL}/${category}/${character}/${set}/cover.webp?v=${coverVersion}`,


          images: images.map(
            (image) =>
              `${GALLERY_BASE_URL}/${category}/${character}/${set}/${image}`,
          ),
          isR18: set.toLowerCase().startsWith("r18_"),
        };
      });

    return {
      slug: slugify(category, character),
      category,
      title: titleMap[character] ?? character,
      sets,
    };
  });
});

const output = `// 自動生成ファイル。編集しないでください。

export type GallerySet = {
  slug: string;
  title: string;
  cover: string;
  images: string[];
  isR18: boolean;
};

export type Gallery = {
  slug: string;
  category: string;
  title: string;
  sets: GallerySet[];
};

export const galleries: Gallery[] = ${JSON.stringify(galleries, null, 2)};
`;

fs.writeFileSync(outputFile, output);

console.log("✅ gallery.ts generated!");
console.log("Characters:", galleries.length);
