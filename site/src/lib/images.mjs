/**
 * Screenshots are committed as PNG or JPEG. Pages show a smaller WebP copy, and
 * the original opens when the image is enlarged.
 */
import sharp from 'sharp';

export const RASTER = /\.(png|jpe?g)$/i;
export const webpOf = (path) => `${path}.webp`;
export const toWebp = (file) => sharp(file).rotate().resize({ width: 1600, withoutEnlargement: true }).webp({ quality: 82 }).toBuffer();

/** Width and height as displayed, i.e. after any EXIF rotation. */
export async function sizeOf(file) {
  const { width, height, orientation = 1 } = await sharp(file).metadata();
  return orientation >= 5 ? { width: height, height: width } : { width, height };
}
