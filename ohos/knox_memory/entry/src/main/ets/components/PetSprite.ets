import { PET_FRAME_COUNT, PetMood } from '../model/Types';

const FRAME_MS = 80;

/**
 * Plays the numbered PNG sequence for the current mood from
 * resources/rawfile/pet/<mood>/NN.png, mirroring lib/pet/pet.dart's
 * PetSprite (which reads assets/<mood>/NN.png via the Flutter asset bundle).
 */
@Component
export struct PetSprite {
  @Prop @Watch('onMoodChanged') mood: PetMood = PetMood.Standing;
  @Prop spriteSize: number = 220;
  @State private frame: number = 1;
  private timer: number | null = null;

  aboutToAppear(): void {
    this.restart();
  }

  aboutToDisappear(): void {
    if (this.timer != null) clearInterval(this.timer);
  }

  private onMoodChanged(): void {
    this.restart();
  }

  private restart(): void {
    if (this.timer != null) clearInterval(this.timer);
    this.frame = 1;
    const total = PET_FRAME_COUNT[this.mood] ?? 1;
    if (total < 2) return;
    this.timer = setInterval(() => {
      this.frame = (this.frame % total) + 1;
    }, FRAME_MS);
  }

  build() {
    Image($rawfile(`pet/${this.mood}/${this.pad(this.frame)}.png`))
      .width(this.spriteSize)
      .height(this.spriteSize)
      .objectFit(ImageFit.Contain)
      .interpolation(ImageInterpolation.Medium)
  }

  private pad(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }
}
