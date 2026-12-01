import random

rng = random.Random(30122026)
print("equal model order, reversed barycenters|MODEL_ORDER|2,9,0,x;2,1,0,x")
print("first separate|MODEL_ORDER|x,9,0,FIRST_SEPARATE;x,1,0,x")
print("cross group|ONLY_WITHIN_GROUP|1,9,0,x;2,1,1,x")
print("reverse group|ENFORCED|1,0,1,x;2,1,0,x")
for i in range(2048):
    fields = []
    for j in range(rng.randrange(1, 21)):
        fields.append(
            ",".join(
                [
                    rng.choice(["x", "0", "1", "2", "3", "2147483647"]),
                    rng.choice(
                        [
                            "x",
                            "-0.0",
                            "0.0",
                            "1",
                            "2",
                            "2",
                            "3",
                            "NaN",
                            "Infinity",
                            "-Infinity",
                        ]
                    ),
                    str(rng.choice([0, 1, 2, 3, 4, 128, 128])),
                    rng.choice(["x"] * 10 + ["FIRST_SEPARATE", "LAST_SEPARATE"]),
                ]
            )
        )
    print(
        f"{i}|{rng.choice(['MODEL_ORDER', 'ONLY_WITHIN_GROUP', 'ENFORCED'])}|{';'.join(fields)}"
    )
