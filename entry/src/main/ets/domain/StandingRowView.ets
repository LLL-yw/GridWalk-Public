export interface StandingRowView {
  id: string;
  originalName?: string;
  number?: string;
  position: number;
  pending?: boolean;
  provisional?: boolean;
  positionLabel?: string;
  name: string;
  subtitle: string;
  code: string;
  points: number;
  color: string;
  artworkKey: string;
  portrait: boolean;
  teamMark?: string;
}
