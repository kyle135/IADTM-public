# Charon: the story

Author: Kyle D. Gilsdorf. A draft. It gives away the end. The game tells it bit by bit, and never all at once.

## Settled by the author, 2026-12-31

1. **The drug companies were one of the main beginnings of the end.** Each solves one medical problem and makes another. The
   next company exists only to fix that one, and makes another again, until all of them just make each other rich.
2. **The hospital's loudspeakers explain that the end of the world is upon us,** in the tone of a hospital.
3. **Aliens actually run the drug companies.** Nobody finds that out until the quest is nearly complete. In the end we go to space and kill them.
4. **From the hospital he comes out on the road:** the fight in the street that this project began with, with its vehicles and crates.
   It is only the beginning of the end there: some places are okay, some are starting. It can be played: [CHARON.md](CHARON.md#level-2-the-road).
   At its end waits the laboratory on wheels: somebody who isn't from here floats in one of its tanks, and its business plan has a page for the other planets.
5. **There has to be a river Styx,** and it lies between every two levels. What the makers pour away ends up in it. The ferry takes a fare, from the
   score, as the hospital does. The last crossing goes up instead of across, into space. On the title he crosses it already.
   The river is beautiful at first, an in-between place at dawn, and decays from crossing to crossing (the author, 2027-01-01). The first two crossings can be played: [CHARON.md](CHARON.md#playing-it). On the second, after the road, the river burns, and each crossing costs more than the last.
6. **To get to the river he has to take a Ker,** "one pill a lifetime", as others had a coin under the tongue. So nobody knows whether the river is
   real or a side effect.
7. **He is an anti-hero: a salesman.** He used to sell for all five makers, Lethe to people who then needed Lyssa, and was employee of the month. He doesn't
   want to save the world, he disputes his bill. When he learns who owns the makers, he learns who he worked for.

## How he looks (approved by the author, 2026-12-31)

On holiday from everything. A yellow Hawaiian shirt with buttons, which ends at his belt, over a small belly; khaki shorts, brown sandals, a gold watch that
has stopped. Red sunglasses in a wire frame. His hair, a brownish red, has gone from the front. Stubble, and a cigarette that is really a thermometer. A
red necktie, worn as a scarf, trails behind him. His sample case is on his back, the five makers' marks on it scratched out; the hospital's bracelet, a thin
band, is on his left wrist.

Changed by the author on 2027-01-01: on the title and in the game he wears a pale leisure suit over the shirt, clogs, and no tie. He wakes up in the hospital's gown and finds the suit near the end of the hospital. The suit, the torn suit and the gown then show how badly he is hurt. The shirt and shorts are kept for a fitting moment later.
 He slouches, one hand in his pocket, and reads his bill.
When he is left standing he shoots finger guns at whoever is watching: **"ASK YOUR DOCTOR"**.

He is in the game like this. The recordings of the fight in the street and of level 1 keep the man with the coat. `make salesman` has him on show on the
ZedBoard, from all sides (`sw/charon/salesman.c`); `art/charon_salesman.py` draws him, and a sheet of him.

## The circle (agreed by the author, 2026-12-31)

The five makers that are already on every crate and wall, each with the next one's customers:

| Maker | Cures | And causes | Which is treated by |
| --- | --- | --- | --- |
| Lethe | Pain: one forgets it | One forgets everything else too, and stays in bed | Lyssa |
| Lyssa | Staying in bed | Rage, and biting | Ate |
| Ate | Rage: it burns off | One is on fire | Ker |
| Ker | Fire: it cools down, for good | Death, mostly. Some walk on: these are the ghouls | Ara |
| Ara | Walking about dead: she watches over them | Being watched. Nobody sleeps any more | Lethe, to forget it |

## What is told where (agreed by the author, 2026-12-31)

| Where | What the player learns | What only makes sense later |
| --- | --- | --- |
| Asclepius Hospital | The end of the world runs on time. Each cure is the next one's illness | "The owners could not be reached. They are above this kind of thing." |
| The road | The makers' trucks deliver to each other. Nobody else is left to buy | All five have the same address on their trucks |
| The second crossing | All five deliver to one address, ONE OVERHEAD WAY, and he takes his second Ker of a lifetime | How one can take it twice |
| The laboratory on wheels | The outbreak is in the business plan | The plan has a column for another planet |
| One Overhead Way | All five makers are in one building, on one line, each beside the one whose customers it makes | The lift's display ends at 3, and the building doesn't |
| Near the end | Who the owners are | |
| Space | The bill, this time for them | |

## The loudspeakers

In the game: a chime, a woman or a man reads it out through a loudspeaker in a corridor, and it is in two lines on the screen. The first comes after ten seconds, then
one about every half minute, always in this order, and only when fewer than six enemies are about. The music steps back for it. Words, voices and how the recordings were made are in
`art/charon_voice.py`; the recordings are in `art/voice`. The voices are Piper's, and the screams are real ones (all from sources that allow it, named in that file).

Most are read to their end. **Somebody screams** before the end of 3 and 17, and the microphone falls down. In 16 **the tape runs down**. In 13 a man **taps the microphone**, asks it whether it is on, and begs for help;
then he says what he is paid for. A joke is told once: when all have been read and it begins again, these four are left out.

1. Good morning. The end of the world is running on time.
2. Lethe helps you forget the pain. And the stairs. And your name.
3. Visitors are kindly asked not to be eaten in the corridors.
4. Too forgetful to get out of bed? That is the Lethe. Try Lyssa.
5. The fire outside is not a drill. Drills have been cancelled.
6. Lyssa users may bite. This is normal. Ate burns the anger right off.
7. The morgue is full. Please wait to be called before dying.
8. On fire? That is the Ate. Ker cools you down. For good.
9. Will the owner of the burning city please move it.
10. Still walking after Ker? Ara will keep an eye on you.
11. The cure has been found. We are working on a cure for it.
12. Cannot sleep while Ara watches? Lethe helps you forget.
13. Is this on? Hello? Is this thing on? Oh, thank God. Please, if anyone can hear me, they are in the break room! They ate the coffee machine! They ate Kevin! I have a family! A dental plan! Please, please, send somebody! Thank you for choosing Asclepius.
14. Our five partners thank each other for another record year.
15. The end of the world is not covered by your plan.
16. The owners could not be reached. They are above this kind of thing.
17. Thank you for your patients. We will take more.
