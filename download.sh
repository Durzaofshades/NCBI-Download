#!/bin/bash

# TODO
# make sure no duplicate indexes
# descend taxonomic tree, so input is not limited to species

query() {
	taxon="$1"
	output="$2"
	srun conda run \
		--name ncbi-download \
	datasets summary taxonomy taxon \
		"$taxon" \
	> ${output} # 2>".log"
	return 0
}

# Temporarily cd into target directory and download NCBI taxon
download() {
	id="$1"
	dir="$2"
	( 
	cd "${dir}"
	srun conda run \
		--name ncbi-download \
	datasets download genome taxon \
		"${id}" >> ".log" 2>&1
	)
	return 0
}

get_scientific_name() {
	filepath="${1}"
	name=$(jq '.reports[0].taxonomy.current_scientific_name.name' "${filepath}")
	name=$(echo $name | sed 's/\"//g')
	echo "${name}"
	return 0
}

set -u
# set -x

data="./data"
taxon="$1"
requested_count="$2"

echo "" > ".log"
mkdir -p "${data}"
mkdir -p "${data}/temp"
mkdir -p "${data}/genomes"

metadata="${data}/query.json"
query "${taxon}" ${metadata}

children=($(jq '.reports[0].taxonomy.children' ${metadata} | sed 's/,//g'))
rank=$(jq '.reports[0].taxonomy.rank' ${metadata})
tax_id=$(jq '.reports[0].taxonomy.tax_id' ${metadata})
name=$(jq '.reports[0].taxonomy.current_scientific_name.name' ${metadata})
children_size="${#children[@]}"
finished_count=0

# if [ "${rank}" !~ "*SPECIES*" ]; then
# 	echo "Incorrect Taxonomic Level, got '${rank}' expected \'SPECIES\'"
# 	exit 1
# fi

echo << TAXON_INFO
Query: ${taxon}
Name: ${name}
Rank: ${rank}
Taxonomic ID: ${tax_id}
TAXON_INFO

zip_file="./ncbi_dataset.zip"

strain_metadata="./strain"
indeces=[]
finished_count="1"

while [[ ${finished_count} -le ${requested_count} ]]; do
	echo "- ${finished_count} / ${requested_count}"
	index=$(($RANDOM % $children_size))
	id="${children[index]}"
	echo "- Downloading Metadata for ID:${id}"
	query "${id}" "${strain_metadata}"

	strain_name="$(get_scientific_name "${strain_metadata}")"
	if [ "${strain_name}" == "null" ]; then
		echo "Scientific name not found: Trying Again"
		# continue
	else
		echo "- Name found: ${strain_name}"
	fi

	strain_dir="${data}/$(echo ${strain_name} | sed 's/ /_/g')"
	mkdir "${strain_dir}"

	echo "- Downloading Genome for ID: ${id}"
	download "${id}" "${data}"

	zip_path="${data}/${zip_file}"
	if [ ! -f "${zip_path}" ]; then
		echo "- Genome Unavailable: Trying Again"
		continue
	fi

	srun unzip -q "${zip_path}" -d "${data}/temp"

	genomes=($(find "${data}/temp" -iname "*.fna"))
	outpath=$(echo "${data}/genomes/${strain_name}.fna" | sed 's/ /_/g')
	mv "${genomes[0]}" "${outpath}"
	rm -r "${data}/ncbi_dataset.zip"
	rm -r "${data}/temp"

	if [ $? -ne 0 ]; then
		echo "- Unknown Error: Trying Again"
		continue
	fi

	echo ""
	finished_count=$((finished_count + 1))
done

echo "Finished Downloading Genomes"

exit 0
